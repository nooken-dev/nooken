//! Explicit handoff on quit and opt-in crash recovery. Only the trusted local
//! editor receives these bytes. Project files are never opened or written
//! here. The encrypted copy is intentionally excluded from island backups.
use super::{Session, error, integer};
use crate::save;
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    fs,
    io::ErrorKind,
    path::{Path, PathBuf},
};
use windows::{
    Win32::{
        Foundation::{HLOCAL, LocalFree},
        Security::Cryptography::{
            CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptProtectData, CryptUnprotectData,
        },
    },
    core::w,
};

const FILE_LIMIT: usize = 8 * 1024 * 1024;
const BATCH_LIMIT: usize = FILE_LIMIT * 2;
const ENCODED_LIMIT: u64 = 6 * BATCH_LIMIT as u64 + 1024 * 1024;
const INVALID: &str = "A tab couldn't be kept. Save a copy of your work before quitting.";
const LOCKED: &str = "Can't restore this corner's local drafts with this Windows account. The saved drafts are still on disk.";
const BUSY: &str = "Wait for your files to finish saving before keeping drafts.";
const LIMIT: &str = "Keep at most 64 drafts and 16 MiB of text per corner. Save some tabs first.";

fn binding(key: &Value, project: &Path) -> [u8; 32] {
    let normalized = project
        .to_string_lossy()
        .replace('\\', "/")
        .trim_end_matches('/')
        .to_lowercase();
    let scope = json!(["Puffin Bay editor drafts v1", key, normalized]);
    *blake3::hash(scope.to_string().as_bytes()).as_bytes()
}

fn path(root: &Path, binding: &[u8; 32]) -> PathBuf {
    let filename = format!("{}.dpapi", blake3::Hash::from_bytes(*binding).to_hex());
    root.join("Workbench").join("Drafts").join(filename)
}

fn seal(data: &[u8], scope: &[u8; 32], protect: bool) -> Result<Vec<u8>, String> {
    let input = CRYPT_INTEGER_BLOB {
        cbData: data.len().try_into().map_err(error)?,
        pbData: data.as_ptr().cast_mut(),
    };
    let salt = CRYPT_INTEGER_BLOB {
        cbData: 32,
        pbData: scope.as_ptr().cast_mut(),
    };
    let mut output = CRYPT_INTEGER_BLOB::default();
    // SAFETY: DPAPI treats both input buffers as read-only, copies all data
    // before returning and owns the output until the matching LocalFree.
    let result = unsafe {
        if protect {
            CryptProtectData(
                &input,
                w!("Puffin Bay Workbench"),
                Some(&salt),
                None,
                None,
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut output,
            )
        } else {
            CryptUnprotectData(
                &input,
                None,
                Some(&salt),
                None,
                None,
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut output,
            )
        }
    };
    if result.is_err() || output.pbData.is_null() {
        return Err(if protect {
            "Windows couldn't protect these drafts. Save your files first."
        } else {
            LOCKED
        }
        .to_owned());
    }
    // SAFETY: authenticated DPAPI output has cbData initialized bytes and
    // its buffer must be released exactly once through LocalFree.
    let bytes = unsafe {
        let v = std::slice::from_raw_parts(output.pbData, output.cbData as usize).to_vec();
        let _ = LocalFree(Some(HLOCAL(output.pbData.cast())));
        v
    };
    Ok(bytes)
}

#[derive(Default)]
pub(super) struct Drafts {
    generation: u32,
    pub pending: Option<u32>,
    pub problem: Option<String>,
    pub count: usize,
    saw_dirty: bool,
    unreadable: bool,
    automatic: bool,
    worker: Option<(u64, std::thread::JoinHandle<Result<usize, String>>)>,
}

pub(super) fn available(root: &Path, list: &str) -> Result<Value, String> {
    let items: Value = serde_json::from_str(list).map_err(error)?;
    let projects = items.as_object().ok_or("Choose a work corner.")?;
    let mut result = Vec::new();
    for (key, value) in projects {
        let Some(name) = value.as_str() else { continue };
        let at = Path::new(name);
        if !at.is_absolute() {
            continue;
        }
        if path(root, &binding(&json!(key), at)).is_file() {
            result.push(key);
        }
    }
    Ok(json!({"available":result}))
}

fn store(root: &Path, scope: [u8; 32], items: Vec<Value>) -> Result<usize, String> {
    let count = items.len();
    let mut document = json!({"version":1});
    document["items"] = Value::Array(items);
    let file = path(root, &scope);
    let protected = seal(&serde_json::to_vec(&document).map_err(error)?, &scope, true)?;
    if protected.len() as u64 > ENCODED_LIMIT {
        return Err(LIMIT.into());
    }
    fs::create_dir_all(file.parent().ok_or(INVALID)?).map_err(error)?;
    save::atomic(&file, &protected)?;
    Ok(count)
}

impl Session {
    // A local opt-in belongs to this project path and this corner. It cannot
    // be turned on by project files or an island archive from another PC.
    fn recovery_marker(&self) -> PathBuf {
        path(&self.root, &binding(&self.key, &self.project)).with_extension("enabled")
    }

    pub(super) fn set_recovery(
        &mut self,
        enabled: bool,
        events: &mut Vec<Value>,
    ) -> Result<(), String> {
        let marker = self.recovery_marker();
        if enabled {
            if self.drafts.unreadable {
                return Err(LOCKED.into());
            }
            fs::create_dir_all(marker.parent().ok_or(INVALID)?).map_err(error)?;
            save::atomic(&marker, b"1")?;
        } else {
            // A copy already in progress still belongs to its user. Keep it
            // until a save or explicit discard, even after recovery is off.
            self.finish_checkpoint(true, events);
            match fs::remove_file(marker) {
                Ok(()) => {}
                Err(e) if e.kind() == ErrorKind::NotFound => {}
                Err(e) => return Err(error(e)),
            }
        }
        self.drafts.automatic = enabled;
        Ok(())
    }

    pub(super) fn checkpoint(&mut self, id: u64, request: &Value) -> Result<(), String> {
        if !self.drafts.automatic {
            return Err("Turn on draft recovery for this corner first.".into());
        }
        if self.drafts.unreadable {
            return Err(LOCKED.into());
        }
        if !self.ready
            || !self.dirty
            || self.awaiting_session
            || self.drafts.pending.is_some()
            || self.drafts.worker.is_some()
        {
            return Err(BUSY.into());
        }
        let items = self.checked_drafts(&request["items"])?;
        let root = self.root.clone();
        let scope = binding(&self.key, &self.project);
        // Keep the file system, serialization and DPAPI calls off the render thread.
        let job = std::thread::Builder::new()
            .name("Work corner recovery".into())
            .spawn(move || store(&root, scope, items))
            .map_err(error)?;
        self.drafts.worker = Some((id, job));
        Ok(())
    }

    pub(super) fn finish_checkpoint(&mut self, wait: bool, events: &mut Vec<Value>) {
        if !wait
            && self
                .drafts
                .worker
                .as_ref()
                .is_none_or(|(_, task)| !task.is_finished())
        {
            return;
        }
        let Some((id, task)) = self.drafts.worker.take() else {
            return;
        };
        let saved = task
            .join()
            .unwrap_or_else(|_| Err("The recovery worker stopped.".into()));
        let result = saved.map(|count| {
            self.drafts.count = count;
            self.drafts.saw_dirty = true;
            events.push(json!({"cmd":"protected_drafts","key":self.key}));
            json!({})
        });
        self.reply(id, result);
    }

    // Reject unbound paths or objects and duplicate tabs. Deliberately keep
    // the base hash even if the working file has since moved or disappeared.
    fn checked_drafts(&self, items: &Value) -> Result<Vec<Value>, String> {
        let items = items.as_array().ok_or(INVALID)?;
        if items.is_empty() {
            return Err(INVALID.into());
        }
        if items.len() > 64 {
            return Err(LIMIT.into());
        }
        let mut ids = HashSet::new();
        let mut total = 0;
        let mut result = Vec::with_capacity(items.len());
        for item in items {
            let text = item["text"].as_str().ok_or(INVALID)?;
            if text.len() > FILE_LIMIT || text.contains('\0') {
                return Err(INVALID.into());
            }
            total += text.len();
            if total > BATCH_LIMIT {
                return Err(LIMIT.into());
            }
            let hash = item["hash"].as_str().ok_or(INVALID)?;
            let fresh = item["fresh"].as_bool().ok_or(INVALID)?;
            let current = item["active"].as_bool().ok_or(INVALID)?;
            let file = item.get("file").ok_or(INVALID)?;
            let mut checked = if file.is_null() && fresh {
                Value::Null
            } else {
                self.file_ref(file)?
            };
            if let Some(fields) = checked.as_object_mut() {
                fields.remove("cursor");
            }
            let identity = if checked.is_null() {
                "untitled".to_owned()
            } else {
                self.locator(&checked)?.to_string()
            };
            if !ids.insert(identity)
                || checked.to_string().len() > 16000
                || (fresh && (!hash.is_empty() || checked["asset"].is_string()))
                || (!fresh && (hash.len() != 64 || !hash.bytes().all(|c| c.is_ascii_hexdigit())))
            {
                return Err(INVALID.into());
            }
            let cursor = &item["cursor"];
            let line = integer(&cursor["line"], 1).clamp(1, 8_388_609);
            let column = integer(&cursor["column"], 1).clamp(1, 8_388_609);
            result.push(json!({"file":checked,"text":text,"hash":hash,"fresh":fresh,
                "cursor":{"line":line,"column":column},"active":current}));
        }
        Ok(result)
    }

    fn restore_drafts(&mut self) -> Result<Option<Vec<Value>>, String> {
        let scope = binding(&self.key, &self.project);
        let folder = path(&self.root, &scope);
        match fs::metadata(&folder) {
            Ok(info) if info.is_file() && info.len() <= ENCODED_LIMIT => {}
            Err(e) if e.kind() == ErrorKind::NotFound => return Ok(None),
            _ => return Err(LOCKED.into()),
        }
        let bytes = fs::read(&folder).map_err(|_| LOCKED)?;
        let data = seal(&bytes, &scope, false)?;
        let doc: Value = serde_json::from_slice(&data).map_err(|_| LOCKED)?;
        if doc["version"] != 1 {
            return Err(LOCKED.into());
        }
        let items = self.checked_drafts(&doc["items"])?;
        self.drafts.count = items.len();
        Ok(Some(items))
    }

    pub(super) fn ready_drafts(&mut self, workspace: &mut Value, events: &mut Vec<Value>) {
        self.finish_checkpoint(true, events);
        self.drafts.automatic = self.recovery_marker().is_file();
        workspace["recovery"] = json!(self.drafts.automatic);
        match self.restore_drafts() {
            Ok(Some(items)) => {
                workspace["drafts"] = Value::Array(items);
                events.push(
                    json!({"cmd":"restored_drafts","key":self.key,"count":self.drafts.count}),
                );
            }
            Ok(None) => {}
            Err(e) => {
                self.drafts.unreadable = true;
                events.push(json!({"cmd":"error","error":e}));
            }
        }
    }

    pub(super) fn begin_drafts(&mut self) {
        self.finish_checkpoint(true, &mut vec![]);
        self.drafts.generation = self.drafts.generation.wrapping_add(1);
        self.drafts.pending = None;
        self.drafts.problem = None;
        if !self.dirty {
            return;
        }
        if self.drafts.unreadable {
            self.drafts.problem = Some(LOCKED.into());
            return;
        }
        if !self.ready || self.awaiting_session {
            self.drafts.problem = Some(BUSY.into());
            return;
        }
        let query = self.drafts.generation;
        self.drafts.pending = Some(query);
        self.outbox
            .push_back(json!({"cmd":"drafts-query","query":query}));
    }

    pub(super) fn receive_drafts(&mut self, request: &Value) -> Result<(), String> {
        let query = request["query"]
            .as_u64()
            .and_then(|n| u32::try_from(n).ok())
            .ok_or(INVALID)?;
        if self.drafts.pending != Some(query) {
            return Err("No matching request to keep drafts.".into());
        }
        self.drafts.pending = None;
        let result = self.write_drafts(request);
        if let Err(problem) = &result {
            self.drafts.problem = Some(problem.clone());
        }
        result
    }

    fn write_drafts(&mut self, request: &Value) -> Result<(), String> {
        if let Some(s) = request["error"].as_str().filter(|s| !s.is_empty()) {
            return Err(s.chars().take(220).collect());
        }
        let items = self.checked_drafts(&request["items"])?;
        self.drafts.count = store(&self.root, binding(&self.key, &self.project), items)?;
        self.drafts.saw_dirty = true;
        Ok(())
    }

    pub(super) fn drafts_changed(&mut self, events: &mut Vec<Value>) {
        // The last save may arrive a frame after the checkpoint. Resolve the
        // old worker first so no late write can resurrect discarded buffers.
        if !self.dirty {
            self.finish_checkpoint(true, events);
        }
        if self.drafts.count == 0 {
            return;
        }
        if self.dirty {
            self.drafts.saw_dirty = true;
        } else if self.drafts.saw_dirty {
            match self.forget_drafts() {
                Ok(()) => events.push(json!({"cmd":"resolved_drafts","key":self.key})),
                Err(e) => events.push(json!({"cmd":"error","error":e})),
            }
        }
    }

    pub(super) fn discard_drafts(&mut self) -> Result<(), String> {
        self.forget_drafts()?;
        // shutdown() performs a final poll. No queued checkpoint may undo
        // this explicit discard. Leave the persisted preference alone.
        self.drafts.automatic = false;
        Ok(())
    }

    pub(super) fn forget_drafts(&mut self) -> Result<(), String> {
        self.finish_checkpoint(true, &mut vec![]);
        self.drafts.pending = None;
        if self.drafts.count == 0 || !self.drafts.saw_dirty {
            return Ok(());
        }
        let file = path(&self.root, &binding(&self.key, &self.project));
        match fs::remove_file(file) {
            Ok(()) => {}
            Err(e) if e.kind() == ErrorKind::NotFound => {}
            Err(_) => {
                return Err(
                    "Could not clear the saved local draft. Close other copies and retry.".into(),
                );
            }
        }
        self.drafts.count = 0;
        self.drafts.saw_dirty = false;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn session(root: &Path, key: &str) -> Session {
        let mut s = Session::new(
            root,
            root.join("Studio"),
            &json!({"key":key,"files":[{"asset":"photo_note","name":"work.md"},{"relative":"src/tide.ts"}]}),
        );
        s.ready = true;
        s
    }
    fn sample() -> Value {
        json!([
            {"file":{"relative":"src/tide.ts"},"text":"const secretDraft = '你好 🦀';\r\n","hash":"a".repeat(64),"cursor":{"line":7,"column":4},"active":true,"fresh":false},
            {"file":null,"text":"Draft without a name","hash":"","cursor":{"line":1,"column":2},"active":false,"fresh":true},
            {"file":{"asset":"photo_note","name":"work.md"},"text":"Island copy","hash":"b".repeat(64),"cursor":{"line":33,"column":1},"active":false,"fresh":false},
            {"file":{"relative":"new.md"},"text":"New file","hash":"","cursor":{"line":1,"column":1},"active":false,"fresh":true}
        ])
    }
    fn keep(s: &mut Session, items: &Value) -> Result<(), String> {
        s.dirty = true;
        s.begin_drafts();
        let query = s.outbox.pop_front().unwrap();
        assert_eq!(query["cmd"], "drafts-query");
        s.receive_drafts(&json!({"query":query["query"],"items":items}))
    }

    #[test]
    fn recovery_requires_a_local_choice_in_this_corner_and_a_dirty_editor() {
        let d = tempfile::tempdir().unwrap();
        let mut s = session(d.path(), "studio");
        let mut events = vec![];
        let change = json!({"id":36,"cmd":"protection","enabled":true});
        let data = json!({"id":37,"cmd":"checkpoint","items":sample()});
        s.receive(change.clone(), false, &mut events);
        assert_eq!(s.outbox.pop_front().unwrap()["ok"], false);
        s.dirty = true;
        s.receive(data.clone(), true, &mut events);
        assert_eq!(s.outbox.pop_front().unwrap()["ok"], false);
        assert!(!s.recovery_marker().exists());
        s.receive(change, true, &mut events);
        assert_eq!(s.outbox.pop_front().unwrap()["ok"], true);
        assert!(s.recovery_marker().is_file());
        s.dirty = false;
        assert!(s.checkpoint(38, &data).is_err());
        let mut workspace = json!({});
        let mut peer = session(d.path(), "paper");
        peer.ready_drafts(&mut workspace, &mut events);
        assert_eq!(workspace["recovery"], false);
        let mut other = Session::new(
            d.path(),
            d.path().join("Elsewhere"),
            &json!({"key":"studio"}),
        );
        other.ready_drafts(&mut workspace, &mut events);
        assert_eq!(workspace["recovery"], false);
        drop(s);
        let mut s = session(d.path(), "studio");
        s.ready_drafts(&mut workspace, &mut events);
        assert_eq!(workspace["recovery"], true);
        s.dirty = true;
        // The editor can be tucked away while its approved copy completes.
        s.receive(data.clone(), false, &mut events);
        assert!(s.outbox.is_empty());
        assert!(s.checkpoint(39, &data).is_err());
        s.finish_checkpoint(true, &mut events);
        assert_eq!(
            s.outbox.pop_front().unwrap(),
            json!({"ok":true,"id":37,"data":{}})
        );
        assert_eq!(
            events,
            json!([{"cmd":"protected_drafts","key":"studio"}])
                .as_array()
                .unwrap()
                .clone()
        );
        s.set_recovery(false, &mut events).unwrap();
        assert!(!s.recovery_marker().exists());
        assert!(s.checkpoint(40, &data).is_err());
        assert_eq!(Value::Array(s.restore_drafts().unwrap().unwrap()), sample());
        assert!(!s.project.exists());
        s.discard_drafts().unwrap();
        assert!(s.restore_drafts().unwrap().is_none());
    }

    #[test]
    fn a_background_write_cannot_resurrect_a_save_or_explicit_discard() {
        let d = tempfile::tempdir().unwrap();
        let mut events = vec![];
        let mut s = session(d.path(), "studio");
        s.set_recovery(true, &mut events).unwrap();
        s.dirty = true;
        let data = json!({"items":sample()});
        s.checkpoint(1, &data).unwrap();
        s.dirty = false;
        s.drafts_changed(&mut events);
        assert!(s.restore_drafts().unwrap().is_none());
        assert_eq!(events.last().unwrap()["cmd"], "resolved_drafts");
        s.dirty = true;
        s.checkpoint(2, &data).unwrap();
        s.discard_drafts().unwrap();
        assert!(s.checkpoint(3, &data).is_err());
        assert!(s.restore_drafts().unwrap().is_none());
        assert!(s.recovery_marker().exists());
    }

    #[test]
    fn manual_quit_wins_and_an_unreadable_copy_survives() {
        let d = tempfile::tempdir().unwrap();
        let mut events = vec![];
        let mut s = session(d.path(), "studio");
        s.set_recovery(true, &mut events).unwrap();
        s.dirty = true;
        let data = json!({"items":sample()});
        s.checkpoint(1, &data).unwrap();
        s.begin_drafts();
        assert_eq!(s.outbox.pop_front().unwrap()["id"], 1);
        let query = s.outbox.pop_front().unwrap()["query"].clone();
        assert!(s.checkpoint(2, &data).is_err());
        let mut items = sample();
        items[0]["text"] = json!("Typed last");
        s.receive_drafts(&json!({"items":items,"query":query}))
            .unwrap();
        assert_eq!(Value::Array(s.restore_drafts().unwrap().unwrap()), items);
        let locked = path(d.path(), &binding(&s.key, &s.project));
        fs::write(&locked, b"damaged").unwrap();
        drop(s);
        let mut s = session(d.path(), "studio");
        s.ready_drafts(&mut json!({}), &mut events);
        s.dirty = true;
        assert!(s.checkpoint(3, &data).is_err());
        s.discard_drafts().unwrap();
        assert_eq!(fs::read(locked).unwrap(), b"damaged");
    }

    #[test]
    fn only_a_current_native_quit_query_can_request_a_manual_snapshot() {
        let d = tempfile::tempdir().unwrap();
        let mut s = session(d.path(), "studio");
        let data = sample();
        assert!(s.receive_drafts(&json!({"query":1,"items":data})).is_err());
        assert!(s.restore_drafts().unwrap().is_none());
        s.dirty = true;
        s.begin_drafts();
        let old = s.outbox.pop_front().unwrap();
        s.begin_drafts();
        let current = s.outbox.pop_front().unwrap();
        assert!(
            s.receive_drafts(&json!({"query":old["query"],"items":data}))
                .is_err()
        );
        assert_eq!(s.drafts.pending, Some(2));
        assert!(
            s.receive_drafts(&json!({"query":current["query"],"items":[],"error":"Save pending"}))
                .is_err()
        );
        assert_eq!(s.drafts.problem.as_deref(), Some("Save pending"));
        assert!(s.drafts.pending.is_none() && !d.path().join("Workbench").exists());
    }
    #[test]
    fn encrypted_batches_round_trip_across_processes_without_project_access() {
        let d = tempfile::tempdir().unwrap();
        let data = sample();
        let mut s = session(d.path(), "studio");
        keep(&mut s, &data).unwrap();
        assert_eq!(s.drafts.count, 4);
        let scope = binding(&s.key, &s.project);
        let bytes = fs::read(path(d.path(), &scope)).unwrap();
        assert!(!bytes.windows(11).any(|w| w == b"secretDraft"));
        assert!(seal(&bytes, &binding(&json!("other"), &s.project), false).is_err());
        assert!(!s.project.exists());
        assert_eq!(
            available(
                d.path(),
                &json!({"studio":s.project,"paper":s.project,"missing":"unbound"}).to_string()
            )
            .unwrap(),
            json!({"available":["studio"]})
        );
        drop(s);
        let mut s = session(d.path(), "studio");
        assert_eq!(Value::Array(s.restore_drafts().unwrap().unwrap()), data);
        s.drafts_changed(&mut vec![]);
        assert!(path(d.path(), &scope).exists());
        s.dirty = true;
        s.drafts_changed(&mut vec![]);
        s.dirty = false;
        s.drafts_changed(&mut vec![]);
        assert!(!path(d.path(), &scope).exists());
        assert!(!s.project.exists());
    }

    #[test]
    fn a_misplaced_or_damaged_snapshot_is_never_loaded_or_overwritten() {
        let d = tempfile::tempdir().unwrap();
        let mut s = session(d.path(), "studio");
        keep(&mut s, &sample()).unwrap();
        let own = path(d.path(), &binding(&s.key, &s.project));
        let mut peer = session(d.path(), "paper");
        let other = path(d.path(), &binding(&peer.key, &peer.project));
        fs::copy(&own, &other).unwrap();
        let mut welcome = json!({});
        let mut events = vec![];
        peer.ready_drafts(&mut welcome, &mut events);
        assert!(welcome.get("drafts").is_none() && peer.drafts.unreadable);
        assert_eq!(events[0]["cmd"], "error");
        peer.dirty = true;
        peer.begin_drafts();
        assert!(peer.drafts.problem.is_some() && peer.drafts.pending.is_none());
        peer.forget_drafts().unwrap();
        assert_eq!(fs::read(other).unwrap(), fs::read(&own).unwrap());
        fs::write(&own, b"broken").unwrap();
        assert!(s.restore_drafts().is_err());
    }

    #[test]
    fn bad_drafts_do_not_replace_the_previous_successful_set() {
        let d = tempfile::tempdir().unwrap();
        let mut s = session(d.path(), "studio");
        let data = sample();
        keep(&mut s, &data).unwrap();
        let mut bad = data.clone();
        for file in [
            json!({"relative":"../outside.md"}),
            json!({"asset":"other"}),
            json!(null),
        ] {
            bad[0]["file"] = file;
            assert!(keep(&mut s, &bad).is_err());
        }
        let mut bad = data.clone();
        bad[1] = bad[0].clone();
        assert!(keep(&mut s, &bad).is_err());
        bad[1] = data[1].clone();
        bad[1]["text"] = Value::String("x".repeat(FILE_LIMIT + 1));
        assert!(s.checked_drafts(&bad).is_err());
        bad[1]["text"] = Value::String("x".repeat(FILE_LIMIT));
        bad[0]["text"] = Value::String("y".repeat(FILE_LIMIT));
        assert!(s.checked_drafts(&bad).is_err());
        assert_eq!(Value::Array(s.restore_drafts().unwrap().unwrap()), data);
        s.forget_drafts().unwrap();
        assert!(s.restore_drafts().unwrap().is_none());
    }
}

//! Bounded history for island text objects. A restore always creates a new
//! object, even when some other application has the original open for writing.
use super::{Context, TEXT_LIMIT, WRITE, bring, info, msg, save, store, text_file};
use serde_json::{Value, json};
use std::{
    fs,
    io::{ErrorKind, Read},
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

const COUNT: usize = 20;
const BUDGET: u64 = 32 * 1024 * 1024;
const PREVIEW: usize = 48 * 1024;

#[cfg(target_os = "linux")]
fn local(meta: &fs::Metadata) -> bool {
    !meta.is_symlink()
}

#[cfg(windows)]
fn local(meta: &fs::Metadata) -> bool {
    use std::os::windows::fs::MetadataExt;
    meta.file_attributes() & windows::Win32::Storage::FileSystem::FILE_ATTRIBUTE_REPARSE_POINT.0
        == 0
}

fn folder(root: &Path, asset: &str) -> Result<PathBuf, String> {
    let path = store(root, asset)?;
    for p in [root.join("Objects"), path.clone()] {
        let meta = fs::symlink_metadata(&p).map_err(msg)?;
        if !meta.is_dir() || !local(&meta) {
            return Err("Open an island copy to see its history.".into());
        }
    }
    let dir = path.join("Versions");
    match fs::symlink_metadata(&dir) {
        Ok(meta) if meta.is_dir() && local(&meta) => {}
        Err(e) if e.kind() == ErrorKind::NotFound => {}
        _ => return Err("Choose an island copy with a local version folder.".into()),
    }
    Ok(dir)
}

struct Version {
    id: String,
    stamp: u64,
    bytes: u64,
}
impl Version {
    fn hash(&self) -> &str {
        &self.id[17..]
    }
    fn path(&self, dir: &Path) -> PathBuf {
        dir.join(format!("{}.rev", self.id))
    }
}

fn entries(dir: &Path) -> Result<Vec<Version>, String> {
    let mut list = Vec::new();
    let items = match fs::read_dir(dir) {
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(list),
        it => it.map_err(msg)?,
    };
    for row in items {
        let row = row.map_err(msg)?;
        let file = row.file_name();
        let Some(id) = file.to_str().and_then(|n| n.strip_suffix(".rev")) else {
            continue;
        };
        if id.len() != 81
            || !id.is_ascii()
            || id.as_bytes()[16] != b'-'
            || !id[17..].bytes().all(|b| b.is_ascii_hexdigit())
        {
            continue;
        }
        let Ok(stamp) = u64::from_str_radix(&id[..16], 16) else {
            continue;
        };
        let meta = row.metadata().map_err(msg)?;
        if local(&meta) && meta.is_file() && meta.len() <= TEXT_LIMIT {
            list.push(Version {
                id: id.into(),
                stamp,
                bytes: meta.len(),
            });
        }
    }
    list.sort_unstable_by_key(|v| std::cmp::Reverse(v.stamp));
    Ok(list)
}

// The caller has checked the optimistic write hash and holds the file lock.
pub(super) fn remember(root: &Path, asset: &str, old: &[u8], hash: &str) -> Result<(), String> {
    let dir = folder(root, asset)?;
    let prior = entries(&dir)?;
    if prior.first().is_some_and(|p| p.hash() == hash) {
        return Ok(());
    }
    if !dir.exists() {
        fs::create_dir(&dir).map_err(msg)?;
    }
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(msg)?
        .as_nanos() as u64;
    let stamp = prior
        .first()
        .map_or(now, |p| now.max(p.stamp.saturating_add(1)));
    let path = dir.join(format!("{stamp:016x}-{hash}.rev"));
    save::atomic(&path, old)?;
    let mut total = old.len() as u64;
    for (index, rev) in prior.iter().enumerate() {
        total = total.saturating_add(rev.bytes);
        if index + 1 >= COUNT || total > BUDGET {
            // Only rotate the older, internally generated history entries.
            // A locked revision can wait for the next save.
            let _ = fs::remove_file(rev.path(&dir));
        }
    }
    Ok(())
}

fn read_checked(path: &Path) -> Result<Vec<u8>, String> {
    let mut data = Vec::new();
    fs::File::open(path)
        .map_err(msg)?
        .take(TEXT_LIMIT + 1)
        .read_to_end(&mut data)
        .map_err(msg)?;
    if data.len() as u64 > TEXT_LIMIT {
        return Err("This version is too large to preview.".into());
    }
    Ok(data)
}

fn excerpt(text: &str, offset: usize) -> Value {
    let start = text.floor_char_boundary(if text.len() <= PREVIEW {
        0
    } else {
        offset
            .saturating_sub(PREVIEW / 3)
            .min(text.len().saturating_sub(PREVIEW))
    });
    let end = text.floor_char_boundary((start + PREVIEW).min(text.len()));
    json!({"excerpt":&text[start..end],"clipped":start!=0 || end!=text.len(),
        "row":text[start..offset].bytes().filter(|&b|b==b'\n').count()})
}

pub(super) fn run(ctx: &Context, root: &Path, args: &Value) -> Result<Value, String> {
    let asset = args["asset"].as_str().ok_or("Choose an island file.")?;
    let guard = WRITE.lock().map_err(msg)?;
    let dir = folder(root, asset)?;
    let meta = info(root, asset)?;
    let name = meta["filename"]
        .as_str()
        .filter(|s| text_file(s))
        .ok_or("Choose an island text file.")?;
    let entries = entries(&dir)?;
    match args["action"].as_str() {
        Some("list") => {
            let list: Vec<Value> = entries
                .iter()
                .map(|v| json!({"id":v.id,"bytes":v.bytes,"time":v.stamp/1_000_000}))
                .collect();
            Ok(json!({"versions":list,"max_count":COUNT,"budget":BUDGET}))
        }
        Some(action @ ("copy" | "show")) => {
            let id = args["version"].as_str().ok_or("Choose a version.")?;
            let selected = entries
                .iter()
                .find(|v| v.id == id)
                .ok_or("This version has expired. Reload the list.")?;
            let bytes = read_checked(&selected.path(&dir))?;
            if blake3::hash(&bytes).to_hex().as_str() != selected.hash() {
                return Err("This revision has changed on disk. Choose a different one.".into());
            }
            if action == "copy" {
                drop(guard);
                let label = format!("Recovered {name}");
                let name = if super::safe_leaf(&label) && text_file(&label) {
                    &label
                } else {
                    name
                };
                return bring(ctx, root, name, bytes.as_slice(), bytes.len() as u64);
            }
            let current = read_checked(Path::new(
                meta["path"]
                    .as_str()
                    .ok_or("Your current file is missing.")?,
            ))?;
            drop(guard);
            let before = std::str::from_utf8(&bytes).map_err(msg)?;
            let after = std::str::from_utf8(&current).map_err(msg)?;
            let shared = before
                .bytes()
                .zip(after.bytes())
                .take_while(|(a, b)| a == b)
                .count();
            let offset = before
                .floor_char_boundary(shared)
                .min(after.floor_char_boundary(shared));
            let row = before[..offset].bytes().filter(|&b| b == b'\n').count();
            Ok(
                json!({"earlier":excerpt(before,offset),"current":excerpt(after,offset),
                "identical":before==after,"line":row+1,"bytes":current.len()}),
            )
        }
        _ => Err("Unknown version action.".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn recovery_never_replaces_the_current_file_and_rejects_changes() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let ctx = Context::isolated();
        let first = "A first line\nWind: 西南\n";
        let obj = bring(&ctx, root, "Log.md", first.as_bytes(), first.len() as u64).unwrap();
        let call = |name: &str, args: Value| super::super::execute(&ctx, root, name, &args);
        let id = &obj["asset"];
        let read = |id: &Value| call("read", json!({"asset":id})).unwrap();
        let hash = read(id)["hash"].clone();
        let update =
            |hash: &Value, text: &str| call("write", json!({"asset":id,"hash":hash,"text":text}));
        let list =
            || call("versions", json!({"asset":id,"action":"list"})).unwrap()["versions"].clone();
        update(&hash, first).unwrap();
        assert_eq!(list(), json!([]));
        let next = "A first line\nWind: 西北\n";
        update(&hash, next).unwrap();
        assert!(update(&hash, "Conflicting").is_err());
        let entries = list();
        assert_eq!(entries.as_array().unwrap().len(), 1);
        let rev = |what: &str, ver: &Value| {
            call("versions", json!({"asset":id,"action":what,"version":ver}))
        };
        let key = &entries[0]["id"];
        let shown = rev("show", key).unwrap();
        assert_eq!(shown["line"], 2);
        assert_eq!(shown["earlier"]["excerpt"], first);
        assert_eq!(shown["current"]["excerpt"], next);
        let other = rev("copy", key).unwrap();
        assert_ne!(&other["asset"], id);
        assert_eq!(read(&other["asset"])["text"], first);
        assert_eq!(read(id)["text"], next);
        assert!(rev("show", &json!("../content/Log.md")).is_err());
        let path = folder(root, id.as_str().unwrap())
            .unwrap()
            .join(format!("{}.rev", key.as_str().unwrap()));
        fs::write(&path, "edited").unwrap();
        assert!(rev("copy", key).is_err());
        assert!(rev("show", key).is_err());
    }
}

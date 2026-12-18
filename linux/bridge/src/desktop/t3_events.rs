//! One observer per hosted T3 Code launch. Read only the local v2 status
//! projections. Never open the event stream, message bodies or tool payloads.
use rusqlite::{Connection, OpenFlags, OptionalExtension};
use serde_json::{Value, json};
use std::{
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
    process::Command,
    sync::{Arc, Mutex, mpsc},
    thread,
    time::{Duration, Instant},
};

// Start with threads so the (thread_id, status) index skips historical runs.
// A cancelled run can retain an unresolved request. Only a pending interaction
// on a node of a *live* run takes priority over other work in this profile.
const ACTIVE: &str = "
SELECT r.run_id, r.status,
       EXISTS (
         SELECT 1 FROM orchestration_v2_projection_runtime_requests q
         JOIN orchestration_v2_projection_nodes n ON n.node_id=q.node_id
         WHERE q.thread_id=r.thread_id AND n.run_id=r.run_id AND q.status='pending'
           AND q.kind IN ('user_input','command','file-read','file-change','permission','mcp-elicitation')
       ) AS attention,
       (SELECT i.type FROM orchestration_v2_projection_turn_items i
         WHERE i.run_id=r.run_id AND i.status IN ('running','waiting')
         ORDER BY i.ordinal DESC LIMIT 1) AS item,
       t.thread_id
FROM orchestration_v2_projection_threads t
CROSS JOIN orchestration_v2_projection_runs r ON r.thread_id=t.thread_id
WHERE t.deleted_at IS NULL AND t.archived_at IS NULL
  AND r.status IN ('preparing','starting','running','waiting') AND r.completed_at IS NULL
ORDER BY attention DESC, r.requested_at DESC";

fn activity(phase: &str, attention: bool, item: &str) -> &'static str {
    if attention {
        return "question";
    }
    match item {
        "command_execution" => "command",
        "file_change" => "edit",
        "file_search" => "search",
        "file_read" | "image_view" => "read",
        "web_search" => "web",
        "proposed_plan" | "todo_list" => "plan",
        "assistant_message" => "reply",
        "subagent" | "dynamic_tool" | "mcp_tool_call" => "tool",
        "secret_request" | "approval_request" | "user_input_request" => "question",
        _ if matches!(phase, "preparing" | "starting") => "start",
        _ => "think",
    }
}

#[derive(Default)]
struct Watch {
    db: Option<(u64, Connection)>,
    version: Option<i64>,
    run: Option<String>,
    active_threads: Vec<String>,
}

impl Watch {
    // Only the observer thread accesses SQLite. An idle profile needs one
    // change counter per interval, independent of application frame rate.
    fn read(&mut self, path: &Path) -> Option<&'static str> {
        let meta = path.symlink_metadata().ok()?;
        if !meta.is_file() {
            return None;
        }
        if self.db.as_ref().map(|(ino, _)| *ino) != Some(meta.ino()) {
            let db = Connection::open_with_flags(
                path,
                OpenFlags::SQLITE_OPEN_READ_ONLY
                    | OpenFlags::SQLITE_OPEN_NO_MUTEX
                    | OpenFlags::SQLITE_OPEN_NOFOLLOW,
            )
            .ok()?;
            db.busy_timeout(Duration::ZERO).ok()?;
            db.execute_batch("PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;")
                .ok()?;
            self.db = Some((meta.ino(), db));
            self.version = None;
        }
        let db = &self.db.as_ref()?.1;
        let version = db.query_row("PRAGMA data_version", [], |r| r.get(0)).ok()?;
        if self.version == Some(version) {
            return Some("");
        }
        // One worker represents the whole window. Keep the newest activity
        // while allowing an older concurrent thread to drive its own preview.
        let mut query = db.prepare(ACTIVE).ok()?;
        let mut rows = query.query([]).ok()?;
        let mut current = None;
        self.active_threads.clear();
        while let Some(row) = rows.next().ok()? {
            let phase: String = row.get(1).ok()?;
            let item: Option<String> = row.get(3).ok()?;
            let action = activity(
                &phase,
                row.get(2).ok()?,
                item.as_deref().unwrap_or_default(),
            );
            if current.is_none() || action == "question" {
                current = Some((row.get::<_, String>(0).ok()?, action));
            }
            if action == "question" {
                self.active_threads.clear();
                break;
            }
            if matches!(phase.as_str(), "running" | "waiting") {
                self.active_threads.push(row.get(4).ok()?);
            }
        }
        let result = if let Some((run, action)) = current {
            self.run = Some(run);
            action
        } else if let Some(run) = self.run.as_ref() {
            // Report completion once, and only for work actually observed.
            let status: Option<String> = db
                .query_row(
                    "SELECT status FROM orchestration_v2_projection_runs WHERE run_id=?1",
                    [run],
                    |row| row.get(0),
                )
                .optional()
                .ok()?;
            self.run = None;
            match status.as_deref() {
                Some("completed") => "done",
                Some("failed") => "failed",
                _ => "idle",
            }
        } else {
            ""
        };
        self.version = Some(version);
        Some(result)
    }
}

#[derive(Default)]
struct Marker {
    activity: &'static str,
    serial: u64,
    active_threads: Vec<String>,
}

pub(super) struct Events {
    marker: Arc<Mutex<Marker>>,
    stop: mpsc::Sender<()>,
    worker: Option<thread::JoinHandle<()>>,
}

impl Events {
    pub(super) fn start(command: &Command, home: &Path) -> Option<Self> {
        if std::env::var_os("PUFFIN_T3_EVENTS").is_some_and(|v| v == "0") {
            return None;
        }
        let profile = command
            .get_envs()
            .find(|(key, _)| *key == "T3CODE_HOME")
            .map(|(_, value)| value.map(PathBuf::from))
            .unwrap_or_else(|| std::env::var_os("T3CODE_HOME").map(PathBuf::from))
            .unwrap_or_else(|| home.join(".t3"));
        if !profile.is_absolute() {
            return None;
        }
        Self::observe(profile.join("userdata/statev2.sqlite"))
    }

    fn observe(path: PathBuf) -> Option<Self> {
        let (stop, quit) = mpsc::channel();
        let marker = Arc::new(Mutex::new(Marker::default()));
        let output = marker.clone();
        let worker = thread::Builder::new()
            .name("t3-activity".into())
            .spawn(move || {
                let mut watch = Watch::default();
                let mut last_ok = Instant::now();
                loop {
                    let action = match watch.read(&path) {
                        Some(action) => {
                            last_ok = Instant::now();
                            action
                        }
                        // T3 creates/migrates this database after startup. Tolerate
                        // transient locks, then clear stale workers on profile loss.
                        None if last_ok.elapsed() >= Duration::from_secs(4) => {
                            last_ok = Instant::now();
                            let active = watch.run.is_some();
                            watch = Watch::default();
                            if active { "idle" } else { "" }
                        }
                        None => {
                            // Retain the worker through transient locks, but
                            // require fresh confirmation before showing pixels.
                            watch.version = None;
                            output.lock().unwrap().active_threads.clear();
                            ""
                        }
                    };
                    if !action.is_empty() {
                        let mut item = output.lock().unwrap();
                        item.active_threads = std::mem::take(&mut watch.active_threads);
                        if item.activity != action {
                            item.activity = action;
                            item.serial += 1;
                        }
                    }
                    if quit.recv_timeout(Duration::from_millis(250))
                        != Err(mpsc::RecvTimeoutError::Timeout)
                    {
                        break;
                    }
                }
            })
            .ok()?;
        Some(Self {
            marker,
            stop,
            worker: Some(worker),
        })
    }

    pub(super) fn summary(&self) -> Option<Value> {
        let item = self.marker.try_lock().ok()?;
        (item.serial > 0).then(|| json!({"activity":item.activity, "serial":item.serial}))
    }

    // The desktop feed separately establishes that the agent controls the
    // tab. Keep the matching T3 identifiers private to this launch.
    #[cfg(any(feature = "godot", test))]
    pub(super) fn active_thread(&self, thread_id: &str) -> bool {
        !thread_id.is_empty()
            && self
                .marker
                .try_lock()
                .is_ok_and(|item| item.active_threads.iter().any(|active| active == thread_id))
    }
}

impl Drop for Events {
    fn drop(&mut self) {
        let _ = self.stop.send(());
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn wait_for(condition: impl Fn() -> bool) {
        let deadline = Instant::now() + Duration::from_secs(3);
        while !condition() {
            assert!(Instant::now() < deadline, "T3 observer did not update");
            thread::sleep(Duration::from_millis(10));
        }
    }

    // Only the metadata columns exist. Reading a title, prompt, payload,
    // provider response or tool output would break these fixtures.
    fn profile(path: &Path) -> Connection {
        let db = Connection::open(path).unwrap();
        db.execute_batch("
            PRAGMA journal_mode=WAL;
            CREATE TABLE orchestration_v2_projection_threads(thread_id, archived_at, deleted_at);
            CREATE TABLE orchestration_v2_projection_runs(run_id, thread_id, status, requested_at, completed_at);
            CREATE TABLE orchestration_v2_projection_nodes(node_id, run_id);
            CREATE TABLE orchestration_v2_projection_runtime_requests(thread_id, node_id, kind, status);
            CREATE TABLE orchestration_v2_projection_turn_items(run_id, type, status, ordinal);
            INSERT INTO orchestration_v2_projection_threads VALUES ('a',NULL,NULL),('b',NULL,NULL),('c',1,NULL);
            INSERT INTO orchestration_v2_projection_runs VALUES
                ('old','a','cancelled',1,2), ('archived','c','running',9,NULL);
            INSERT INTO orchestration_v2_projection_nodes VALUES ('stale','old'),('new','one');
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('a','stale','user_input','pending');
        ").unwrap();
        db
    }

    #[test]
    fn only_live_requests_take_priority_across_threads() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let mut watch = Watch::default();
        assert_eq!(watch.read(&path), None);
        assert!(!path.exists());
        let db = profile(&path);
        assert_eq!(watch.read(&path), Some(""));
        assert!(watch.db.as_ref().unwrap().1.is_readonly("main").unwrap());
        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES ('one','a','running',3,NULL);
            INSERT INTO orchestration_v2_projection_turn_items VALUES
                ('one','file_search','running',1), ('one','web_search','completed',2);
        ",
        )
        .unwrap();
        assert_eq!(watch.read(&path), Some("search"));
        assert_eq!(watch.read(&path), Some(""));
        db.execute_batch("
            INSERT INTO orchestration_v2_projection_runs VALUES ('two','b','running',4,NULL);
            INSERT INTO orchestration_v2_projection_turn_items VALUES ('two','file_change','running',1);
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('a','new','dynamic_tool_call','pending');
        ").unwrap();
        assert_eq!(watch.read(&path), Some("edit"));
        db.execute_batch("INSERT INTO orchestration_v2_projection_turn_items VALUES ('one','user_input_request','waiting',3)").unwrap();
        assert_eq!(watch.read(&path), Some("question"));
        assert!(watch.active_threads.is_empty());
        db.execute_batch("UPDATE orchestration_v2_projection_turn_items SET status='completed' WHERE type='user_input_request'").unwrap();
        assert_eq!(watch.read(&path), Some("edit"));
        db.execute_batch("INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('a','new','permission','pending')").unwrap();
        assert_eq!(watch.read(&path), Some("question"));
        db.execute_batch(
            "UPDATE orchestration_v2_projection_runs SET status='interrupted' WHERE run_id='one'",
        )
        .unwrap();
        assert_eq!(watch.read(&path), Some("edit"));
        db.execute_batch(
            "UPDATE orchestration_v2_projection_runs SET status='failed' WHERE run_id='two'",
        )
        .unwrap();
        assert_eq!(watch.read(&path), Some("failed"));
        assert_eq!(Watch::default().read(&path), Some(""));
    }

    #[test]
    fn browser_control_must_match_a_live_thread_without_pending_attention() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);
        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES
                ('one','a','running',3,NULL), ('two','b','running',4,NULL);
            INSERT INTO orchestration_v2_projection_turn_items VALUES
                ('one','dynamic_tool','running',1), ('two','reasoning','running',2);
        ",
        )
        .unwrap();
        let events = Events::observe(path.clone()).unwrap();
        wait_for(|| events.active_thread("a") && events.active_thread("b"));
        for unrelated in ["", "A", "a ", "c", "one", "old"] {
            assert!(!events.active_thread(unrelated));
        }
        assert_eq!(
            events.summary(),
            Some(json!({"activity":"think","serial":1}))
        );

        // A request in another thread within this window takes priority.
        db.execute_batch(
            "INSERT INTO orchestration_v2_projection_runtime_requests
            VALUES ('a','new','permission','pending')",
        )
        .unwrap();
        wait_for(|| events.summary() == Some(json!({"activity":"question","serial":2})));
        assert!(!events.active_thread("a") && !events.active_thread("b"));
        db.execute_batch(
            "UPDATE orchestration_v2_projection_runtime_requests
            SET status='resolved' WHERE node_id='new'",
        )
        .unwrap();
        wait_for(|| events.active_thread("a") && events.active_thread("b"));

        // Changes to membership alone do not generate another activity.
        db.execute_batch(
            "UPDATE orchestration_v2_projection_runs
            SET status='completed',completed_at=5 WHERE run_id='one'",
        )
        .unwrap();
        wait_for(|| !events.active_thread("a") && events.active_thread("b"));
        assert_eq!(
            events.summary(),
            Some(json!({"activity":"think","serial":3}))
        );

        let hidden = tmp.path().join("unavailable.sqlite");
        std::fs::rename(&path, &hidden).unwrap();
        wait_for(|| !events.active_thread("b"));
        std::fs::rename(hidden, &path).unwrap();
        wait_for(|| events.active_thread("b"));
        db.execute_batch(
            "UPDATE orchestration_v2_projection_runs
            SET status='interrupted' WHERE run_id='two'",
        )
        .unwrap();
        wait_for(|| events.summary() == Some(json!({"activity":"idle","serial":4})));
        assert!(!events.active_thread("b"));
    }

    #[test]
    fn scoped_window_ignores_personal_and_peer_activity() {
        let tmp = tempfile::tempdir().unwrap();
        let state = tmp.path().join("desk/state");
        let mut command = Command::new("puffin-t3");
        command.env("T3CODE_HOME", &state);
        for dir in [
            tmp.path().join(".t3"),
            tmp.path().join("desk/other"),
            state.clone(),
        ] {
            std::fs::create_dir_all(dir.join("userdata")).unwrap();
            let db = profile(&dir.join("userdata/statev2.sqlite"));
            let (thread_id, category) = if dir == state {
                ("a", "command_execution")
            } else {
                ("b", "web_search")
            };
            db.execute(
                "INSERT INTO orchestration_v2_projection_runs VALUES ('one',?1,'running',5,NULL)",
                [thread_id],
            )
            .unwrap();
            db.execute(
                "INSERT INTO orchestration_v2_projection_turn_items VALUES ('one',?1,'running',1)",
                [category],
            )
            .unwrap();
        }
        let events = Events::start(&command, tmp.path()).unwrap();
        wait_for(|| events.summary().is_some());
        assert!(events.active_thread("a"));
        assert!(!events.active_thread("b"));
        assert_eq!(
            events.summary(),
            Some(json!({"activity":"command","serial":1}))
        );
    }
}

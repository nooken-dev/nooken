//! One observer per hosted T3 Code launch. Read only the local v2 status
//! projections. Never open the event stream, message bodies or tool payloads.
use super::agent::{agent_identifier, chat_title};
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

// App-owned child threads can also have a run. Prefer that row, and use
// the subagent projection for native children whose turn items have a NULL
// run_id. An inline child has no thread of its own and shares the parent's
// run, so only its own node can describe its work or ask for attention.
//
// A thread-first CROSS JOIN can make SQLite walk each open thread's
// history. Ordinary joins let it discard completed work before looking up
// threads, or use a selective per-thread index when one is available.
// Match the IN list of T3's partial recovery index exactly so SQLite can
// use it. Exclude queued runs separately until they start.
const ACTIVE: &str = "
WITH work(thread, parent, source, agent, phase, started, item_run, title) AS (
    SELECT t.thread_id,
           (SELECT s.thread_id FROM orchestration_v2_projection_subagents s
             WHERE s.child_thread_id=t.thread_id ORDER BY s.updated_at DESC LIMIT 1),
           r.run_id, 0, r.status, r.requested_at, r.run_id, t.title
      FROM orchestration_v2_projection_runs r
      JOIN orchestration_v2_projection_threads t ON r.thread_id=t.thread_id
      WHERE r.completed_at IS NULL
        AND r.status IN ('queued','preparing','starting','running','waiting') AND r.status!='queued'
        AND t.deleted_at IS NULL AND t.archived_at IS NULL
    UNION ALL
    SELECT s.child_thread_id, s.thread_id, s.subagent_id, 1, s.status,
           COALESCE(s.started_at,s.updated_at), CASE WHEN s.child_thread_id IS NULL THEN s.run_id END,
           CASE WHEN s.child_thread_id IS NULL THEN t.title ELSE c.title END
      FROM orchestration_v2_projection_subagents s
      JOIN orchestration_v2_projection_threads t ON s.thread_id=t.thread_id
      LEFT JOIN orchestration_v2_projection_threads c ON c.thread_id=s.child_thread_id
      LEFT JOIN orchestration_v2_projection_runs r ON r.run_id=s.run_id
      WHERE s.completed_at IS NULL AND s.status IN ('pending','running','waiting')
        AND t.deleted_at IS NULL AND t.archived_at IS NULL
        AND c.deleted_at IS NULL AND c.archived_at IS NULL
        AND (r.status IS NULL OR r.status NOT IN ('cancelled','interrupted','rolled_back'))
)
SELECT w.thread, w.parent, w.source, w.agent, w.phase,
       EXISTS (
         SELECT 1 FROM orchestration_v2_projection_runtime_requests q
         JOIN orchestration_v2_projection_nodes n ON n.node_id=q.node_id
         WHERE q.thread_id=COALESCE(w.thread,w.parent) AND n.run_id IS w.item_run
           AND CASE WHEN w.thread IS NULL THEN n.node_id=w.source ELSE n.kind!='subagent' END
           AND q.status='pending'
           AND q.kind IN ('user_input','command','file-read','file-change','permission','mcp-elicitation')
       ) AS attention,
       (SELECT i.type FROM orchestration_v2_projection_turn_items i
         WHERE i.thread_id=COALESCE(w.thread,w.parent) AND i.run_id IS w.item_run
           AND i.status IN ('running','waiting')
           AND CASE WHEN w.thread IS NULL THEN i.node_id=w.source AND i.type!='subagent'
                    ELSE i.type='subagent' OR NOT EXISTS (
                        SELECT 1 FROM orchestration_v2_projection_subagents s
                         WHERE s.subagent_id=i.node_id AND s.thread_id=i.thread_id)
               END
         ORDER BY i.ordinal DESC LIMIT 1) AS item,
       w.title
FROM work w
ORDER BY w.agent, attention DESC, w.started DESC, w.source";

// The roster still works with projections that lack optional identity
// columns. Extract only the model selector in SQLite, never the payload.
const RUN_IDENTITY: &str = "
SELECT provider,
       CASE WHEN json_valid(payload_json) THEN json_extract(payload_json, '$.modelSelection.model') END
FROM orchestration_v2_projection_runs WHERE run_id=?1";
const CHILD_IDENTITY: &str = "
SELECT COALESCE(NULLIF(driver, ''), provider),
       CASE WHEN json_valid(payload_json) THEN COALESCE(
           json_extract(payload_json, '$.modelSelection.model'),
           json_extract(payload_json, '$.model')) END
FROM orchestration_v2_projection_subagents WHERE subagent_id=?1";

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
        _ if matches!(phase, "preparing" | "starting" | "pending") => "start",
        _ => "think",
    }
}

#[derive(Clone, PartialEq)]
enum Source {
    Run(String),
    Subagent(String),
    Parent,
}

impl Source {
    // Check only work we actually saw. A closed or archived thread cannot
    // keep an unread reply alive, even if its last run reports completion.
    fn terminal(&self, db: &Connection) -> rusqlite::Result<&'static str> {
        let (sql, id) = match self {
            Self::Run(id) => (
                "SELECT r.status FROM orchestration_v2_projection_runs r
                 JOIN orchestration_v2_projection_threads t ON t.thread_id=r.thread_id
                 WHERE r.run_id=?1 AND t.archived_at IS NULL AND t.deleted_at IS NULL",
                id,
            ),
            Self::Subagent(id) => (
                "SELECT s.status FROM orchestration_v2_projection_subagents s
                 JOIN orchestration_v2_projection_threads t ON t.thread_id=s.thread_id
                 LEFT JOIN orchestration_v2_projection_threads c ON c.thread_id=s.child_thread_id
                 WHERE s.subagent_id=?1 AND t.archived_at IS NULL AND t.deleted_at IS NULL
                   AND c.archived_at IS NULL AND c.deleted_at IS NULL",
                id,
            ),
            Self::Parent => return Ok("idle"),
        };

        let status: Option<String> = db.query_row(sql, [id], |row| row.get(0)).optional()?;

        Ok(match status.as_deref() {
            Some("completed") => "done",
            Some("failed") => "failed",
            _ => "idle",
        })
    }
}

#[derive(Clone, PartialEq)]
struct Worker {
    thread: Option<String>,
    parent: Option<String>,
    source: Source,
    title: String,
    harness: Option<String>,
    model: Option<String>,
    activity: &'static str,
    serial: u64,
    preview: bool,
}

impl Worker {
    fn from_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<Self> {
        let thread: Option<String> = row.get(0)?;
        let phase: String = row.get(4)?;
        let item: Option<String> = row.get(6)?;
        let title: Option<String> = row.get(7)?;
        let activity = activity(&phase, row.get(5)?, item.as_deref().unwrap_or_default());

        Ok(Self {
            preview: thread.is_some() && activity != "question" && matches!(phase.as_str(), "running" | "waiting"),
            thread,
            parent: row.get(1)?,
            source: if row.get(3)? {
                Source::Subagent(row.get(2)?)
            } else {
                Source::Run(row.get(2)?)
            },
            title: chat_title(title.as_deref().unwrap_or_default()),
            harness: None,
            model: None,
            activity,
            serial: 1,
        })
    }

    fn finish(&mut self, activity: &'static str) {
        self.preview = false;

        if self.activity != activity {

            self.activity = activity;
            self.serial += 1;

        }
    }
}

// Slots are append-only for the lifetime of this launch. Only their one-based
// decimal numbers leave the bridge. Thread/run IDs never enter game snapshots.
#[derive(Clone, Default, PartialEq)]
struct Marker {
    activity: &'static str,
    serial: u64,
    lead: Option<usize>,
    workers: Vec<Worker>,
}

impl Marker {
    fn update(&mut self, db: &Connection) -> rusqlite::Result<()> {
        let mut query = db.prepare(ACTIVE)?;
        let mut runs = db.prepare(RUN_IDENTITY).ok();
        let mut children = db.prepare(CHILD_IDENTITY).ok();
        let mut live = vec![false; self.workers.len()];
        let mut lead = None;

        for worker in query.query_map([], Worker::from_row)? {

            let mut worker = worker?;
            let slot = self
                .workers
                .iter()
                .position(|old| old.source == worker.source || (worker.thread.is_some() && old.thread == worker.thread));

            if slot.is_some_and(|index| live[index]) {
                continue;
            }

            let identity = match &worker.source {
                Source::Run(id) => runs.as_mut().map(|q| (q, id)),
                Source::Subagent(id) => children.as_mut().map(|q| (q, id)),
                Source::Parent => None,
            };

            if let Some((query, id)) = identity {
                (worker.harness, worker.model) = query
                    .query_row([id], |row| {

                        let identifier = |index| {
                            row.get_ref(index)
                                .ok()
                                .and_then(|value| value.as_str().ok())
                                .and_then(agent_identifier)
                                .map(str::to_owned)
                        };

                        Ok((identifier(0), identifier(1)))

                    })
                    .unwrap_or_default();
            }

            let index = if let Some(index) = slot {

                let old = &self.workers[index];

                worker.serial = old.serial
                    + u64::from(
                        old.activity != worker.activity
                            || old.source != worker.source
                            || old.thread != worker.thread
                            || old.parent != worker.parent,
                    );
                self.workers[index] = worker;
                live[index] = true;
                index

            } else {

                live.push(true);
                self.workers.push(worker);
                self.workers.len() - 1

            };

            // Preserve the single-window view for older callers. A question
            // affects this worker only, including its preview eligibility.
            if lead.is_none_or(|i: usize| self.workers[index].activity == "question" && self.workers[i].activity != "question") {
                lead = Some(index);
            }

        }

        for (worker, active) in self.workers.iter_mut().zip(live) {
            if !active && worker.activity != "idle" {
                worker.finish(worker.source.terminal(db)?);
            }
        }

        // A child may outlive its parent's turn. Keep the parent's address
        // available without replaying its reply or spawning a visitor.
        for i in 0..self.workers.len() {

            let child = &self.workers[i];

            if child.activity != "idle"
                && let Some(parent) = &child.parent
                && self.slot(parent).is_none()
                && let Some(title) = db
                    .query_row(
                        "SELECT COALESCE(title, '') FROM orchestration_v2_projection_threads
                         WHERE thread_id=?1 AND archived_at IS NULL AND deleted_at IS NULL",
                        [parent],
                        |row| row.get::<_, String>(0),
                    )
                    .optional()?
            {
                self.workers.push(Worker {
                    thread: Some(parent.clone()),
                    parent: None,
                    source: Source::Parent,
                    title: chat_title(&title),
                    harness: None,
                    model: None,
                    activity: "idle",
                    serial: 1,
                    preview: false,
                });
            }

        }

        self.lead = lead.or(self.lead);
        self.aggregate();
        Ok(())
    }

    fn aggregate(&mut self) {
        if let Some(i) = self.lead
            && self.activity != self.workers[i].activity
        {

            self.activity = self.workers[i].activity;
            self.serial += 1;

        }
    }

    fn slot(&self, thread_id: &str) -> Option<usize> {
        if thread_id.is_empty() {
            return None;
        }

        self.workers.iter().position(|w| w.thread.as_deref() == Some(thread_id))
    }

    #[cfg(any(feature = "godot", test))]
    fn addressable(&self, worker: &Worker) -> bool {
        worker.activity != "idle"
            || (worker.thread.is_some()
                && self
                    .workers
                    .iter()
                    .any(|child| child.parent == worker.thread && child.activity != "idle"))
    }

    fn summary(&self) -> Option<Value> {
        self.lead?;

        let workers = self
            .workers
            .iter()
            .enumerate()
            .map(|(index, worker)| {

                let parent = worker
                    .parent
                    .as_deref()
                    .and_then(|id| self.slot(id))
                    .map(|i| (i + 1).to_string())
                    .unwrap_or_default();

                let mut info = json!({"id": (index+1).to_string(), "parent":parent, "inline":worker.thread.is_none(),
                                 "activity":worker.activity, "serial":worker.serial, "selected":false});

                if worker.parent.is_some() && parent.is_empty() {
                    info["subagent"] = json!(true);
                }

                if !worker.title.is_empty() {
                    info["title"] = json!(worker.title);
                }

                if let Some(harness) = &worker.harness {
                    info["harness"] = json!(harness);
                }

                if let Some(model) = &worker.model {
                    info["model"] = json!(model);
                }

                info

            })
            .collect::<Vec<_>>();

        Some(json!({"activity":self.activity, "serial":self.serial, "workers":workers}))
    }
}

#[derive(Default)]
struct Watch {
    db: Option<(u64, Connection)>,
    version: Option<i64>,
    marker: Marker,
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
                OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX | OpenFlags::SQLITE_OPEN_NOFOLLOW,
            )
            .ok()?;

            db.busy_timeout(Duration::ZERO).ok()?;
            db.execute_batch("PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;").ok()?;
            self.db = Some((meta.ino(), db));
            self.version = None;

        }

        let db = &self.db.as_ref()?.1;
        let version = db.query_row("PRAGMA data_version", [], |r| r.get(0)).ok()?;

        if self.version == Some(version) {
            return Some("");
        }

        // Resolve disappearing runs in the same read snapshot as new work.
        // Publish only complete reads so a transient lock cannot split a roster.
        let snapshot = db.unchecked_transaction().ok()?;
        let mut next = self.marker.clone();

        next.update(&snapshot).ok()?;
        snapshot.commit().ok()?;
        self.version = Some(version);

        if next == self.marker {
            return Some("");
        }

        self.marker = next;
        Some(self.marker.activity)
    }

    fn unavailable(&mut self, expired: bool) -> &'static str {
        self.version = None;

        if expired {
            self.db = None;
        }

        let mut changed = false;

        for worker in &mut self.marker.workers {

            changed |= worker.preview || (expired && worker.activity != "idle");
            worker.preview = false;

            if expired {
                worker.finish("idle");
            }

        }

        self.marker.aggregate();
        if changed { self.marker.activity } else { "" }
    }
}

// Assemble the public view once on the observer thread. Each frame only
// needs a copy, which the desktop can annotate with its current selection.
#[derive(Default)]
struct Published {
    summary: Option<Value>,
    #[cfg(any(feature = "godot", test))]
    marker: Marker,
}

pub(super) struct Events {
    latest: Arc<Mutex<Published>>,
    stop: mpsc::Sender<()>,
    worker: Option<thread::JoinHandle<()>>,
}

impl Events {
    pub(super) fn start(command: &Command, home: &Path) -> Option<Self> {
        if std::env::var_os("NOOKEN_T3_EVENTS").is_some_and(|v| v == "0") {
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
        let latest = Arc::new(Mutex::new(Published::default()));
        let output = latest.clone();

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

                        // Retain workers through transient locks but stop
                        // showing pixels immediately on any failed read.
                        None => watch.unavailable(last_ok.elapsed() >= Duration::from_secs(4)),
                    };

                    if !action.is_empty() {

                        let next = Published {
                            summary: watch.marker.summary(),
                            #[cfg(any(feature = "godot", test))]
                            marker: watch.marker.clone(),
                        };

                        *output.lock().unwrap() = next;

                    }

                    if quit.recv_timeout(Duration::from_millis(250)) != Err(mpsc::RecvTimeoutError::Timeout) {
                        break;
                    }

                }

            })
            .ok()?;

        Some(Self {
            latest,
            stop,
            worker: Some(worker),
        })
    }

    pub(super) fn summary(&self) -> Option<Value> {
        self.latest.try_lock().ok()?.summary.clone()
    }

    #[cfg(any(feature = "godot", test))]
    pub(super) fn worker_for_thread(&self, thread_id: &str) -> Option<String> {
        let snapshot = self.latest.try_lock().ok()?;
        let marker = &snapshot.marker;
        let slot = marker.slot(thread_id)?;

        marker.addressable(&marker.workers[slot]).then(|| (slot + 1).to_string())
    }

    #[cfg(any(feature = "godot", test))]
    pub(super) fn thread_for_worker(&self, id: &str) -> Option<String> {
        let number: usize = id.parse().ok()?;

        if id != number.to_string() {
            return None;
        }

        let snapshot = self.latest.try_lock().ok()?;
        let worker = snapshot.marker.workers.get(number.checked_sub(1)?)?;

        if !snapshot.marker.addressable(worker) {
            return None;
        }

        worker.thread.clone().or_else(|| worker.parent.clone())
    }

    // The desktop feed separately establishes that the agent controls the
    // tab. Keep the matching T3 identifiers private to this launch.
    #[cfg(any(feature = "godot", test))]
    pub(super) fn active_thread(&self, thread_id: &str) -> bool {
        self.latest.try_lock().is_ok_and(|snapshot| {
            snapshot
                .marker
                .slot(thread_id)
                .is_some_and(|slot| snapshot.marker.workers[slot].preview)
        })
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

    // Only metadata columns exist. Prompts, payloads and results are absent.
    fn profile(path: &Path) -> Connection {
        let db = Connection::open(path).unwrap();

        db.execute_batch(
            "
            PRAGMA journal_mode=WAL;
            CREATE TABLE orchestration_v2_projection_threads(thread_id, archived_at, deleted_at, title);
            CREATE TABLE orchestration_v2_projection_runs(run_id, thread_id, status, requested_at, completed_at);
            CREATE TABLE orchestration_v2_projection_nodes(node_id, run_id, kind);
            CREATE TABLE orchestration_v2_projection_runtime_requests(thread_id, node_id, kind, status);
            CREATE TABLE orchestration_v2_projection_turn_items(thread_id, run_id, node_id, type, status, ordinal);
            CREATE TABLE orchestration_v2_projection_subagents(
                subagent_id, thread_id, run_id, child_thread_id, status, started_at, updated_at, completed_at);
            INSERT INTO orchestration_v2_projection_threads VALUES
                ('a',NULL,NULL,'Ferry repairs'),('b',NULL,NULL,'Lantern supplies'),('c',1,NULL,NULL);
            INSERT INTO orchestration_v2_projection_runs VALUES
                ('old','a','cancelled',1,2), ('archived','c','running',9,NULL);
            INSERT INTO orchestration_v2_projection_nodes VALUES ('stale','old','run'),('new','one','run');
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('a','stale','user_input','pending');
        ",
        )
        .unwrap();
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
                ('a','one',NULL,'file_search','running',1), ('a','one',NULL,'web_search','completed',2);
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("search"));
        assert_eq!(watch.read(&path), Some(""));

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES ('two','b','running',4,NULL);
            INSERT INTO orchestration_v2_projection_turn_items VALUES ('b','two',NULL,'file_change','running',1);
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('a','new','dynamic_tool_call','pending');
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("edit"));

        db.execute_batch("INSERT INTO orchestration_v2_projection_turn_items VALUES ('a','one',NULL,'user_input_request','waiting',3)")
            .unwrap();

        assert_eq!(watch.read(&path), Some("question"));

        assert!(!watch.marker.workers[0].preview);
        assert!(watch.marker.workers[1].preview);

        db.execute_batch("UPDATE orchestration_v2_projection_turn_items SET status='completed' WHERE type='user_input_request'")
            .unwrap();

        assert_eq!(watch.read(&path), Some("edit"));

        db.execute_batch("INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('a','new','permission','pending')")
            .unwrap();

        assert_eq!(watch.read(&path), Some("question"));

        db.execute_batch("UPDATE orchestration_v2_projection_runs SET status='interrupted' WHERE run_id='one'")
            .unwrap();

        assert_eq!(watch.read(&path), Some("edit"));

        db.execute_batch("UPDATE orchestration_v2_projection_runs SET status='failed' WHERE run_id='two'")
            .unwrap();

        assert_eq!(watch.read(&path), Some("failed"));
        assert_eq!(Watch::default().read(&path), Some(""));
    }

    #[test]
    fn queued_runs_and_inactive_items_leave_live_work_unchanged() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);
        let mut watch = Watch::default();

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES
                ('live','a','running',3,NULL), ('one','a','queued',4,NULL), ('two','b','queued',5,NULL);
            INSERT INTO orchestration_v2_projection_turn_items VALUES ('a','live',NULL,'file_read','running',1);
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('a','new','permission','pending');
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("read"));
        assert_eq!(watch.marker.workers.len(), 1);

        assert!(watch.marker.workers[0].preview);

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_turn_items VALUES
                ('a','live',NULL,'web_search','completed',2), ('a','live',NULL,'approval_request','pending',3),
                ('a','old','stale','file_change','waiting',4), ('a','one','new','command_execution','running',5);
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some(""));
        assert_eq!(watch.marker.workers[0].serial, 1);

        // The permission on node 'new' belongs to run 'one' and takes priority as soon as it starts.
        db.execute_batch("UPDATE orchestration_v2_projection_runs SET status='starting' WHERE run_id='one'")
            .unwrap();

        assert_eq!(watch.read(&path), Some("question"));
        assert_eq!(watch.marker.workers.len(), 1);
        assert_eq!(watch.marker.workers[0].serial, 2);

        assert!(!watch.marker.workers[0].preview);
    }

    #[test]
    fn overlapping_runs_share_one_slot_and_prioritize_pending_requests() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);
        let mut watch = Watch::default();

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES
                ('two-b','a','running',4,NULL), ('one','a','waiting',3,NULL), ('two-a','a','running',4,NULL),
                ('ended','a','running',5,6), ('stopped','b','interrupted',7,NULL);
            INSERT INTO orchestration_v2_projection_subagents VALUES
                ('ended-child','a','one','b','running',5,6,6), ('stopped-child','a','one',NULL,'cancelled',7,7,NULL);
            INSERT INTO orchestration_v2_projection_turn_items VALUES
                ('a','two-b',NULL,'file_change','running',1), ('a','two-a',NULL,'file_read','running',1);
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('a','new','permission','pending');
        ",
        )
        .unwrap();

        // The older run needs attention even though two newer runs share its thread.
        assert_eq!(watch.read(&path), Some("question"));
        assert_eq!(watch.marker.workers.len(), 1);

        assert!(!watch.marker.workers[0].preview);

        db.execute_batch("UPDATE orchestration_v2_projection_runtime_requests SET status='resolved' WHERE node_id='new'")
            .unwrap();

        // With equal start times, source ID breaks the tie regardless of scan order.
        assert_eq!(watch.read(&path), Some("read"));
        assert_eq!(watch.marker.workers.len(), 1);
        assert_eq!(watch.marker.workers[0].serial, 2);

        assert!(watch.marker.workers[0].preview);
    }

    #[test]
    fn parallel_workers_keep_equal_actions_and_independent_results() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);
        let mut watch = Watch::default();

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES ('first','a','running',3,NULL);
            INSERT INTO orchestration_v2_projection_subagents VALUES
                ('old-child','a','old','past-child','completed',1,2,2);
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("think"));
        assert_eq!(watch.marker.workers.len(), 1);

        db.execute_batch("INSERT INTO orchestration_v2_projection_runs VALUES ('second','b','running',4,NULL)")
            .unwrap();

        assert_eq!(watch.read(&path), Some("think"));

        let summary = watch.marker.summary().unwrap();

        assert_eq!(summary["serial"], 1);
        assert_eq!(summary["workers"].as_array().unwrap().len(), 2);
        assert_eq!(summary["workers"][0]["title"], "Ferry repairs");
        assert_eq!(summary["workers"][1]["title"], "Lantern supplies");

        for worker in summary["workers"].as_array().unwrap() {

            assert_eq!(worker["activity"], "think");
            assert_eq!(worker["serial"], 1);

        }

        db.execute(
            "UPDATE orchestration_v2_projection_threads SET title=?1 WHERE thread_id='a'",
            ["  Ferry map\nsecond line"],
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("think"));

        let summary = watch.marker.summary().unwrap();

        assert_eq!(summary["workers"][0]["title"], "Ferry map");
        assert_eq!(summary["workers"][0]["serial"], 1);

        db.execute_batch(
            "
            UPDATE orchestration_v2_projection_runs SET status='completed', completed_at=5 WHERE run_id='first';
            UPDATE orchestration_v2_projection_runs SET status='failed', completed_at=5 WHERE run_id='second';
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("failed"));
        assert_eq!(watch.marker.workers[0].activity, "done");
        assert_eq!(watch.marker.workers[1].activity, "failed");

        let mut reopened = Watch::default();

        assert_eq!(reopened.read(&path), Some(""));

        assert!(reopened.marker.summary().is_none());

        db.execute_batch(
            "
            UPDATE orchestration_v2_projection_threads SET archived_at=6 WHERE thread_id='b';
            INSERT INTO orchestration_v2_projection_runs VALUES ('third','a','running',6,NULL);
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("think"));

        let summary = watch.marker.summary().unwrap();

        assert_eq!(summary["workers"][0]["id"], "1");
        assert_eq!(summary["workers"][0]["serial"], 3);
        assert_eq!(summary["workers"][1]["activity"], "idle");

        db.execute_batch(
            "
            UPDATE orchestration_v2_projection_runs SET status='completed', completed_at=7 WHERE run_id='third';
            INSERT INTO orchestration_v2_projection_runs VALUES ('fourth','a','running',7,NULL);
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("think"));
        assert_eq!(watch.marker.workers[0].serial, 4);

        db.execute_batch("UPDATE orchestration_v2_projection_threads SET deleted_at=8 WHERE thread_id='a'")
            .unwrap();

        assert_eq!(watch.read(&path), Some("idle"));
        assert_eq!(watch.marker.workers.len(), 2);
    }

    #[test]
    fn native_children_can_outlive_the_parent_without_reviving_cancelled_work() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES ('one','a','running',3,NULL);
            INSERT INTO orchestration_v2_projection_subagents VALUES
                ('job','a','one','b','pending',4,4,NULL),
                ('stale','a','old',NULL,'running',2,2,NULL);
        ",
        )
        .unwrap();

        let mut watch = Watch::default();

        assert_eq!(watch.read(&path), Some("think"));
        assert_eq!(watch.marker.workers.len(), 2);
        assert_eq!(watch.marker.workers[1].activity, "start");

        db.execute_batch(
            "
            UPDATE orchestration_v2_projection_runs SET status='completed',completed_at=5 WHERE run_id='one';
            UPDATE orchestration_v2_projection_subagents SET status='running' WHERE subagent_id='job';
        ",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("think"));
        assert_eq!(watch.marker.workers[0].activity, "done");

        assert!(watch.marker.workers[1].preview);

        let mut late = Watch::default();

        assert_eq!(late.read(&path), Some("think"));

        let summary = late.marker.summary().unwrap();

        assert_eq!(summary["workers"][0]["parent"], "2");
        assert_eq!(summary["workers"][1]["activity"], "idle");
        assert_eq!(summary["workers"][1]["title"], "Ferry repairs");

        let parent = &late.marker.workers[1];

        assert_eq!(parent.thread.as_deref(), Some("a"));

        assert!(late.marker.addressable(parent));

        db.execute_batch(
            "UPDATE orchestration_v2_projection_subagents
            SET status='failed',completed_at=6 WHERE subagent_id='job'",
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("failed"));
        assert_eq!(watch.marker.workers[0].serial, 2);
        assert_eq!(watch.marker.workers[1].serial, 3);

        assert!(!watch.marker.workers[1].preview);

        db.execute_batch("UPDATE orchestration_v2_projection_threads SET archived_at=7 WHERE thread_id='b'")
            .unwrap();

        assert_eq!(watch.read(&path), Some("idle"));
        assert_eq!(watch.marker.workers[0].activity, "done");
    }

    #[test]
    fn live_models_and_harnesses_belong_to_their_own_workers() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);

        db.execute_batch(
            r#"
            ALTER TABLE orchestration_v2_projection_runs ADD provider;
            ALTER TABLE orchestration_v2_projection_runs ADD payload_json;
            ALTER TABLE orchestration_v2_projection_subagents ADD provider;
            ALTER TABLE orchestration_v2_projection_subagents ADD driver;
            ALTER TABLE orchestration_v2_projection_subagents ADD payload_json;
            INSERT INTO orchestration_v2_projection_runs VALUES ('one','a','running',3,NULL,
                'codex','{"modelSelection":{"model":"gpt-6.3-astra"},"prompt":"private"}');
            INSERT INTO orchestration_v2_projection_subagents VALUES
                ('inline','a','one',NULL,'running',4,4,NULL,'codex','opencode',
                 '{"model":"xiaomi/mimo","none":"private"}'),
                ('missing','a','one',NULL,'running',5,5,NULL,'codex',NULL,'invalid json');
            "#,
        )
        .unwrap();

        let mut watch = Watch::default();

        assert_eq!(watch.read(&path), Some("think"));

        let summary = watch.marker.summary().unwrap();
        let workers = &summary["workers"];

        assert_eq!(workers[0]["harness"], "codex");
        assert_eq!(workers[0]["model"], "gpt-6.3-astra");
        assert_eq!(workers[1]["harness"], "codex");

        assert!(workers[1].get("model").is_none());

        assert_eq!(workers[2]["harness"], "opencode");
        assert_eq!(workers[2]["model"], "xiaomi/mimo");

        assert!(!summary.to_string().contains("private"));

        db.execute(
            "UPDATE orchestration_v2_projection_subagents SET payload_json=?1 WHERE subagent_id='inline'",
            [r#"{"modelSelection":{"model":"anthropic/claude-sonnet-4-6"}}"#],
        )
        .unwrap();

        assert_eq!(watch.read(&path), Some("think"));

        let summary = watch.marker.summary().unwrap();

        assert_eq!(summary["workers"][2]["model"], "anthropic/claude-sonnet-4-6");
        assert_eq!(summary["workers"][2]["serial"], 1);
    }

    #[test]
    fn an_inline_task_can_open_a_parent_that_finished_before_launch() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES ('earlier','a','completed',3,4);
            INSERT INTO orchestration_v2_projection_subagents VALUES
                ('inline','a','earlier',NULL,'running',4,4,NULL);
        ",
        )
        .unwrap();

        let events = Events::observe(path).unwrap();

        wait_for(|| events.summary().is_some());

        let summary = events.summary().unwrap();

        assert_eq!(summary["workers"][0]["activity"], "think");
        assert_eq!(summary["workers"][0]["parent"], "2");
        assert_eq!(summary["workers"][0]["title"], "Ferry repairs");
        assert_eq!(summary["workers"][1]["activity"], "idle");
        assert_eq!(events.worker_for_thread("a").as_deref(), Some("2"));
        assert_eq!(events.thread_for_worker("1").as_deref(), Some("a"));

        assert!(!events.active_thread("a"));

        db.execute_batch("UPDATE orchestration_v2_projection_subagents SET status='cancelled'")
            .unwrap();
        wait_for(|| events.worker_for_thread("a").is_none());

        assert!(events.thread_for_worker("1").is_none());
    }

    #[test]
    fn native_and_inline_children_link_to_the_parent_without_duplicating_app_runs() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES ('one','a','running',3,NULL);
            INSERT INTO orchestration_v2_projection_subagents VALUES
                ('delegated','a','one','b','running',5,5,NULL),
                ('inline','a','one',NULL,'running',4,4,NULL);
            INSERT INTO orchestration_v2_projection_nodes VALUES
                ('inline','one','subagent'), ('child-node',NULL,'provider_turn');
            INSERT INTO orchestration_v2_projection_turn_items VALUES
                ('a','one','new','file_read','running',1),
                ('a','one','inline','command_execution','running',2),
                ('b',NULL,'child-node','file_change','running',1);
        ",
        )
        .unwrap();

        let events = Events::observe(path).unwrap();

        wait_for(|| events.summary().is_some());

        let summary = events.summary().unwrap();
        let workers = summary["workers"].as_array().unwrap();

        assert_eq!(workers.len(), 3);
        assert_eq!(workers[0]["activity"], "read");
        assert_eq!(workers[1]["activity"], "edit");
        assert_eq!(workers[2]["activity"], "command");
        assert_eq!(workers[1]["parent"], "1");
        assert_eq!(workers[2]["parent"], "1");
        assert_eq!(workers[2]["inline"], true);
        assert_eq!(events.worker_for_thread("a").as_deref(), Some("1"));
        assert_eq!(events.worker_for_thread("b").as_deref(), Some("2"));
        assert_eq!(events.thread_for_worker("2").as_deref(), Some("b"));
        assert_eq!(events.thread_for_worker("3").as_deref(), Some("a"));

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runtime_requests VALUES
                ('a','inline','permission','pending'), ('b','child-node','user_input','pending');
        ",
        )
        .unwrap();
        wait_for(|| events.summary().is_some_and(|v| v["activity"] == "question"));

        let summary = events.summary().unwrap();

        assert_eq!(summary["workers"][0]["activity"], "read");
        assert_eq!(summary["workers"][1]["activity"], "question");
        assert_eq!(summary["workers"][2]["activity"], "question");

        assert!(events.active_thread("a") && !events.active_thread("b"));

        // App-owned work can have both a run and a subagent projection.
        db.execute_batch(
            "
            UPDATE orchestration_v2_projection_subagents SET status='completed',completed_at=6 WHERE subagent_id='inline';
            INSERT INTO orchestration_v2_projection_runs VALUES ('two','b','running',6,NULL);
            INSERT INTO orchestration_v2_projection_turn_items VALUES ('b','two',NULL,'web_search','running',1);
        ",
        )
        .unwrap();
        wait_for(|| events.summary().is_some_and(|v| v["activity"] == "web"));

        let summary = events.summary().unwrap();
        let workers = summary["workers"].as_array().unwrap();

        assert_eq!(workers.len(), 3);
        assert_eq!(workers[1]["activity"], "web");
        assert_eq!(workers[1]["parent"], "1");
        assert_eq!(workers[2]["activity"], "done");
        assert_eq!(events.thread_for_worker("3").as_deref(), Some("a"));

        db.execute_batch(
            "
            UPDATE orchestration_v2_projection_subagents SET status='cancelled',completed_at=7 WHERE subagent_id='delegated';
            UPDATE orchestration_v2_projection_runs SET status='cancelled',completed_at=7 WHERE run_id='two';
        ",
        )
        .unwrap();
        wait_for(|| events.summary().is_some_and(|v| v["workers"][1]["activity"] == "idle"));

        assert!(events.worker_for_thread("b").is_none());
        assert!(events.thread_for_worker("2").is_none());
        assert!(events.active_thread("a"));
    }

    #[test]
    fn browser_control_and_selection_match_independent_threads() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("statev2.sqlite");
        let db = profile(&path);

        db.execute_batch(
            "
            INSERT INTO orchestration_v2_projection_runs VALUES
                ('one','a','running',3,NULL), ('two','b','running',4,NULL);
            INSERT INTO orchestration_v2_projection_turn_items VALUES
                ('a','one',NULL,'dynamic_tool','running',1), ('b','two',NULL,'reasoning','running',2);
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
            Some(json!({"activity":"think","serial":1, "workers":[
                {"id":"1","parent":"","inline":false,"activity":"think","serial":1,"selected":false,"title":"Lantern supplies"},
                {"id":"2","parent":"","inline":false,"activity":"tool","serial":1,"selected":false,"title":"Ferry repairs"}
            ]}))
        );

        assert_eq!(events.worker_for_thread("a").as_deref(), Some("2"));
        assert_eq!(events.thread_for_worker("1").as_deref(), Some("b"));

        for invalid in ["", "0", "01", "+1", "-1", "b", "3"] {
            assert!(events.thread_for_worker(invalid).is_none());
        }

        // Only the thread waiting for input loses its preview.
        db.execute_batch(
            "INSERT INTO orchestration_v2_projection_runtime_requests
            VALUES ('a','new','permission','pending')",
        )
        .unwrap();
        wait_for(|| events.summary().is_some_and(|v| v["activity"] == "question" && v["serial"] == 2));

        assert!(!events.active_thread("a") && events.active_thread("b"));

        db.execute_batch(
            "UPDATE orchestration_v2_projection_runtime_requests
            SET status='resolved' WHERE node_id='new'",
        )
        .unwrap();
        wait_for(|| events.active_thread("a") && events.active_thread("b"));

        // Completing a peer keeps its address for review. The lead worker
        // keeps its own serial unchanged throughout the other thread's work.
        db.execute_batch(
            "UPDATE orchestration_v2_projection_runs
            SET status='completed',completed_at=5 WHERE run_id='one'",
        )
        .unwrap();
        wait_for(|| !events.active_thread("a") && events.active_thread("b"));

        let summary = events.summary().unwrap();

        assert_eq!(summary["serial"], 3);
        assert_eq!(summary["workers"][0]["serial"], 1);
        assert_eq!(summary["workers"][1]["serial"], 4);
        assert_eq!(summary["workers"][1]["activity"], "done");
        assert_eq!(events.worker_for_thread("a").as_deref(), Some("2"));
        assert_eq!(events.thread_for_worker("2").as_deref(), Some("a"));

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
        wait_for(|| events.summary().is_some_and(|v| v["activity"] == "idle" && v["serial"] == 4));

        assert!(!events.active_thread("b"));
        assert!(events.thread_for_worker("1").is_none());

        assert_eq!(events.summary().unwrap()["workers"][1]["activity"], "done");
    }

    #[test]
    fn scoped_window_ignores_personal_and_peer_activity() {
        let tmp = tempfile::tempdir().unwrap();
        let state = tmp.path().join("desk/state");
        let mut command = Command::new("nooken-t3");

        command.env("T3CODE_HOME", &state);

        for dir in [tmp.path().join(".t3"), tmp.path().join("desk/other"), state.clone()] {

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
                "INSERT INTO orchestration_v2_projection_turn_items VALUES (?1,'one',NULL,?2,'running',1)",
                [thread_id, category],
            )
            .unwrap();

        }

        let events = Events::start(&command, tmp.path()).unwrap();

        wait_for(|| events.summary().is_some());

        assert!(events.active_thread("a"));
        assert!(!events.active_thread("b"));

        assert_eq!(
            events.summary(),
            Some(json!({"activity":"command","serial":1,"workers":[
                {"id":"1","parent":"","inline":false,"activity":"command","serial":1,"selected":false,"title":"Ferry repairs"}
            ]}))
        );
    }
}

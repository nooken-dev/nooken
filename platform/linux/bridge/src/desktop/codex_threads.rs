//! Local metadata for one --no-daemon Codex TUI. Only IDs whose writer
//! lock belongs to the launched binary can enter the roster. In particular,
//! neither a matching project nor a recent turn establishes ownership.
use super::super::agent::{agent_identifier, chat_title};
use rusqlite::{Connection, OpenFlags, OptionalExtension};
use serde_json::{Value, json};

use std::{
    collections::BTreeSet,
    ffi::OsStr,
    fs::{self, File},
    os::fd::AsRawFd,
    path::{Path, PathBuf},
    process::Command,
    sync::{Arc, Mutex, mpsc},
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

// The pinned TUI limits a title field to 32 bytes, replacing the final
// seven characters of a canonical UUID with three periods.
pub(super) fn prefix(id: &str) -> Option<&[u8]> {
    let bytes = match id.strip_suffix("...") {
        Some(short) if short.len() == 29 => short.as_bytes(),
        None if id.len() == 36 => id.as_bytes(),
        _ => return None,
    };

    bytes
        .iter()
        .enumerate()
        .all(|(i, b)| match i {
            8 | 13 | 18 | 23 => *b == b'-',
            _ => matches!(b, b'0'..=b'9' | b'a'..=b'f'),
        })
        .then_some(bytes)
}

#[derive(Clone, PartialEq)]
pub(super) struct Row {
    thread: String,
    parent: Option<String>,
    title: String,
    model: Option<String>,
    loaded: bool,
    turn: Option<String>,
    activity: &'static str,
}

struct Slot {
    row: Row,
    activity: &'static str,
    serial: u64,
}

#[derive(Default)]
pub(super) struct Roster {
    // Append-only launch-local slots. A resumed thread keeps its number.
    slots: Vec<Slot>,
    selected: Option<usize>,
    prefix: Vec<u8>,
    title: &'static str,
}

impl Roster {
    pub(super) fn update(&mut self, rows: Option<Vec<Row>>, prefix: &[u8], title: &'static str) {
        if let Some(rows) = rows {

            // Remember opaque slots but no longer publish a closed worker.
            for slot in &mut self.slots {

                slot.row.loaded = false;
                slot.row.activity = "idle";

            }

            for row in rows {
                if let Some(slot) = self.slots.iter_mut().find(|s| s.row.thread == row.thread) {
                    slot.row = row;
                } else {
                    self.slots.push(Slot {
                        row,
                        activity: "",
                        serial: 0,
                    });
                }
            }

        } else if self.prefix == prefix && self.title == title {
            return;
        }

        self.prefix.clear();
        self.prefix.extend_from_slice(prefix);
        self.title = title;

        let mut matching = self
            .slots
            .iter()
            .enumerate()
            .filter(|(_, s)| s.row.loaded && !prefix.is_empty() && s.row.thread.as_bytes().starts_with(prefix));

        self.selected = matching.next().map(|(i, _)| i).filter(|_| matching.next().is_none());

        for (i, slot) in self.slots.iter_mut().enumerate() {

            let next = match title {
                "think" | "command" if self.selected == Some(i) => title,
                _ => slot.row.activity,
            };

            if slot.activity != next {

                slot.activity = next;
                slot.serial += 1;

            }

        }
    }

    #[cfg(any(feature = "godot", test))]
    pub(super) fn selected(&self, id: &str) -> bool {
        self.selected.is_some_and(|i| id == (i + 1).to_string())
    }

    pub(super) fn summary(&self) -> Option<Value> {
        if self.slots.is_empty() {
            return None;
        }

        let mut workers = Vec::new();

        for (i, slot) in self.slots.iter().enumerate() {

            if !slot.row.loaded && slot.activity == "idle" {
                continue;
            }

            let parent = slot
                .row
                .parent
                .as_ref()
                .and_then(|id| self.slots.iter().position(|s| &s.row.thread == id))
                .map(|p| (p + 1).to_string())
                .unwrap_or_default();

            let mut info = json!({"id":(i+1).to_string(),"parent":parent,"activity":slot.activity,
                "serial":slot.serial,"selected":self.selected == Some(i)});

            if slot.row.parent.is_some() && parent.is_empty() {
                info["subagent"] = json!(true);
            }

            if !slot.row.title.is_empty() {
                info["title"] = json!(slot.row.title);
            }

            if let Some(model) = &slot.row.model {

                info["model"] = json!(model);
                info["harness"] = json!("codex");

            }

            workers.push(info);

        }

        (!workers.is_empty()).then_some(Value::Array(workers))
    }
}

// Hold the actual proc directory, so PID reuse cannot retarget the observer.
fn child_process(children: &File, binary: &Path) -> Option<(u32, File)> {
    use std::os::unix::fs::FileExt;

    let mut ids = [0; 1024];
    let count = children.read_at(&mut ids, 0).ok()?;

    if count == ids.len() {
        return None;
    }

    for pid in std::str::from_utf8(&ids[..count]).ok()?.split_whitespace() {

        let Some(pid) = pid.parse::<u32>().ok() else {
            continue;
        };

        let Ok(process) = File::open(format!("/proc/{pid}")) else {
            continue;
        };

        if proc_path(&process).join("exe").read_link().is_ok_and(|exe| exe == binary) {
            return Some((pid, process));
        }

    }

    None
}

/// The private D-Bus launcher starts both a bus and the selected terminal.
/// Follow only the terminal branch, and only one level below it.
fn cli(children: &File, terminal: Option<&Path>, binary: &Path) -> Option<File> {
    if let Some((_, process)) = child_process(children, binary) {
        return Some(process);
    }

    let (pid, process) = child_process(children, terminal?)?;
    let nested = File::open(proc_path(&process).join(format!("task/{pid}/children"))).ok()?;

    child_process(&nested, binary).map(|(_, process)| process)
}

fn proc_path(process: &File) -> PathBuf {
    PathBuf::from(format!("/proc/self/fd/{}", process.as_raw_fd()))
}

fn owned(process: &File, locks: &Path) -> Option<BTreeSet<String>> {
    let mut ids = BTreeSet::new();

    for entry in fs::read_dir(proc_path(process).join("fd")).ok()?.flatten() {
        // Inspect link names only. Never open or read any of the CLI's files.
        if let Ok(path) = entry.path().read_link()
            && path.parent() == Some(locks)
            && let Some(name) = path.file_name().and_then(OsStr::to_str)
            && let Some(id) = name.strip_suffix(".lock")
            && id.len() == 36
            && prefix(id).is_some()
        {
            ids.insert(id.to_owned());
        }
    }

    Some(ids)
}

fn database(path: &Path) -> Option<Connection> {
    if !path.symlink_metadata().ok()?.is_file() {
        return None;
    }

    let db = Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX | OpenFlags::SQLITE_OPEN_NOFOLLOW,
    )
    .ok()?;

    db.busy_timeout(Duration::ZERO).ok()?;
    db.execute_batch("PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;").ok()?;
    Some(db)
}

#[derive(Default)]
struct Watch {
    since: i64,
    state: Option<Connection>,
    history: Option<Connection>,
    previous: Vec<Row>,
    versions: Option<(i64, Option<i64>)>,
}

impl Watch {
    fn read(&mut self, path: &Path, owned: &BTreeSet<String>) -> Option<bool> {
        if owned.is_empty() && self.previous.is_empty() {
            return Some(false);
        }

        if self.state.is_none() {
            self.state = database(&path.join("state_5.sqlite"));
        }

        if self.history.is_none() {
            // Created lazily on the first turn in an empty profile.
            self.history = database(&path.join("thread_history_1.sqlite"));
        }

        let version = |db: &Connection| db.query_row("PRAGMA data_version", [], |r| r.get(0));
        let versions = (
            version(self.state.as_ref()?).ok()?,
            self.history.as_ref().map(version).transpose().ok()?,
        );

        if self.versions == Some(versions) && self.previous.iter().filter(|r| r.loaded).map(|r| &r.thread).eq(owned.iter()) {
            return Some(false);
        }

        let mut status = self
            .state
            .as_ref()?
            .prepare(
                "SELECT archived, (SELECT parent_thread_id FROM thread_spawn_edges
             WHERE child_thread_id=?1), COALESCE(NULLIF(trim(name), ''), title)
             FROM threads WHERE id=?1",
            )
            .ok()?;
        let mut models = self.state.as_ref()?.prepare("SELECT model FROM threads WHERE id=?1").ok();

        let mut latest = self
            .history
            .as_ref()
            .map(|db| {
                db.prepare(
                    "SELECT turn_id,status,started_at FROM thread_turns WHERE thread_id=?1
             AND (?2 IS NULL OR turn_id=?2) ORDER BY rollout_ordinal DESC LIMIT 1",
                )
            })
            .transpose()
            .ok()?;

        let mut rows = Vec::new();
        // Keep recent replies reviewable across /new. Once the writer lock
        // is gone, never follow another turn started in a different terminal.
        let retained = self
            .previous
            .iter()
            .filter(|r| !owned.contains(&r.thread) && r.turn.is_some() && r.activity != "idle")
            .take(32)
            .map(|r| (&r.thread, r.turn.as_deref()));

        for (thread, prior) in owned.iter().map(|id| (id, None)).chain(retained) {

            let (parent, title) = match status
                .query_row([thread], |r| {

                    let title: Option<String> = r.get(2)?;

                    Ok((r.get::<_, bool>(0)?, r.get(1)?, title))

                })
                .optional()
                .ok()?
            {
                Some((false, parent, title)) => (parent, chat_title(title.as_deref().unwrap_or_default())),
                None if prior.is_none() => (None, String::new()),
                _ => continue,
            };

            let turn = if let Some(query) = &mut latest {
                query
                    .query_row(rusqlite::params![thread, prior], |r| {
                        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?, r.get::<_, Option<i64>>(2)?))
                    })
                    .optional()
                    .ok()?
            } else {
                None
            };

            // /resume can load a completed conversation from any window.
            // Only finish a turn we observed running under this writer lock.
            let seen = turn.as_ref().is_some_and(|(id, _, _)| {
                self.previous
                    .iter()
                    .any(|r| &r.thread == thread && r.turn.as_ref() == Some(id) && r.activity != "idle")
            });

            let activity = match turn.as_ref().map(|(_, s, time)| (s.as_str(), *time)) {
                Some(("inProgress", Some(time))) if prior.is_none() && time >= self.since => "think",
                Some(("completed", _)) if seen => "done",
                Some(("failed", _)) if seen => "failed",
                _ if prior.is_some() => continue,
                _ => "idle",
            };

            rows.push(Row {
                thread: thread.clone(),
                parent,
                title,
                model: models.as_mut().and_then(|query| {

                    let model: String = query.query_row([thread], |r| r.get(0)).ok()?;

                    agent_identifier(&model).map(str::to_owned)

                }),
                loaded: prior.is_none(),
                turn: turn.map(|(id, _, _)| id),
                activity,
            });

        }

        self.versions = Some(versions);

        let changed = rows != self.previous;

        self.previous = rows;
        Some(changed)
    }
}

/// The CLI binary belongs to the installation. Its writer locks and database
/// follow the launched computer, even after its window leaves the desktop.
struct ThreadStorage {
    /// Directory containing the running profile's per-thread locks.
    locks: PathBuf,
    /// Directory containing the running profile's SQLite database.
    database: PathBuf,
}

impl ThreadStorage {
    /// Honor explicit removals as well as overrides on the actual terminal command.
    fn for_command(command: &Command, home: &Path) -> Option<Self> {
        let directory = |key: &str| match command.get_envs().find(|(name, _)| *name == key) {
            Some((_, value)) => value.map(PathBuf::from),
            None => std::env::var_os(key).map(PathBuf::from),
        };

        let profile = directory("CODEX_HOME").unwrap_or_else(|| directory("HOME").as_deref().unwrap_or(home).join(".codex"));
        let database = directory("CODEX_SQLITE_HOME").unwrap_or_else(|| profile.clone());

        if !profile.is_absolute() || !database.is_absolute() {
            return None;
        }

        Some(Self {
            locks: profile.join("thread-writer-locks"),
            database,
        })
    }
}

pub(super) struct Monitor {
    output: Arc<Mutex<Option<Vec<Row>>>>,
    stop: mpsc::Sender<()>,
    worker: Option<thread::JoinHandle<()>>,
}

impl Monitor {
    pub(super) fn start(home: &Path, launcher: u32, command: &Command, terminal: &Path) -> Option<Self> {
        let binary = home.join(super::MANAGED);
        let terminal = terminal.canonicalize().ok();
        let storage = ThreadStorage::for_command(command, home)?;

        let children = File::open(format!("/proc/{launcher}/task/{launcher}/children")).ok()?;
        let (stop, quit) = mpsc::channel();
        let output = Arc::new(Mutex::new(None));
        let shared = output.clone();
        let since = SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_secs() as i64;

        let worker = thread::Builder::new()
            .name("codex-activity".into())
            .spawn(move || {

                let mut watch = Watch { since, ..Watch::default() };
                let mut process = None;
                let mut last_read = Instant::now();

                loop {

                    if process.is_none() {
                        process = cli(&children, terminal.as_deref(), &binary);
                    }

                    let rows = process
                        .as_ref()
                        .and_then(|p| owned(p, &storage.locks))
                        .and_then(|ids| watch.read(&storage.database, &ids));

                    if let Some(changed) = rows {

                        last_read = Instant::now();

                        if changed {
                            *shared.lock().unwrap() = Some(watch.previous.clone());
                        }

                    } else if last_read.elapsed() >= Duration::from_secs(4) {

                        *shared.lock().unwrap() = Some(Vec::new());
                        break;

                    }

                    if quit.recv_timeout(Duration::from_millis(200)) != Err(mpsc::RecvTimeoutError::Timeout) {
                        break;
                    }

                }

            })
            .ok()?;

        Some(Self {
            output,
            stop,
            worker: Some(worker),
        })
    }

    pub(super) fn take(&self) -> Option<Vec<Row>> {
        self.output.try_lock().ok()?.take()
    }
}

impl Drop for Monitor {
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
    use crate::desktop::codex_events::Events;
    use std::os::unix::fs::symlink;

    const ROOT: &str = "01a2884f-927f-7ea3-a078-8624389a7f8d";
    const CHILD: &str = "01a2884f-927f-7ea3-a078-8624389a7f8e";
    const OTHER: &str = "01a2884f-927f-7ea3-a078-9000079a7f8e";

    #[test]
    fn only_follow_the_configured_terminal_below_the_bus_launcher() {
        use std::{io::Write, process::Stdio};

        let terminal = fs::canonicalize("/bin/sh").unwrap();
        let binary = fs::canonicalize("/bin/cat").unwrap();
        let other = std::env::current_exe().unwrap();
        let mut children = tempfile::tempfile().unwrap();
        // Keep the terminal alive until wait() closes the private input pipe.
        let mut process = Command::new(&terminal)
            .args(["-c", "/bin/cat; :"])
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .spawn()
            .unwrap();

        writeln!(children, "{}", process.id()).unwrap();

        let started = Instant::now();

        while cli(&children, Some(&terminal), &binary).is_none() {

            assert!(started.elapsed() < Duration::from_secs(3), "nested client did not start");

            thread::sleep(Duration::from_millis(10));

        }

        assert!(cli(&children, None, &terminal).is_some());
        assert!(cli(&children, None, &binary).is_none());
        assert!(cli(&children, Some(&other), &binary).is_none());
        assert!(process.wait().unwrap().success());
        assert!(cli(&children, Some(&terminal), &binary).is_none());
    }

    #[test]
    fn terminal_storage_tracks_the_launched_profile_and_its_database_override() {
        let mut command = Command::new("terminal");
        let home = Path::new("/installation");

        command
            .env("HOME", "/computer")
            .env_remove("CODEX_HOME")
            .env_remove("CODEX_SQLITE_HOME");

        let settings = ThreadStorage::for_command(&command, home).unwrap();

        assert_eq!(settings.locks, Path::new("/computer/.codex/thread-writer-locks"));
        assert_eq!(settings.database, Path::new("/computer/.codex"));

        command.env("CODEX_HOME", "/profile").env("CODEX_SQLITE_HOME", "/separate");

        let settings = ThreadStorage::for_command(&command, home).unwrap();

        assert_eq!(settings.locks, Path::new("/profile/thread-writer-locks"));
        assert_eq!(settings.database, Path::new("/separate"));

        command.env_remove("CODEX_SQLITE_HOME");

        assert_eq!(ThreadStorage::for_command(&command, home).unwrap().database, Path::new("/profile"));

        command.env("CODEX_HOME", "relative");

        assert!(ThreadStorage::for_command(&command, home).is_none());

        command.env("CODEX_HOME", "/profile").env("CODEX_SQLITE_HOME", "relative");

        assert!(ThreadStorage::for_command(&command, home).is_none());
    }

    #[test]
    fn only_this_process_and_profile_can_supply_thread_ids() {
        let tmp = tempfile::tempdir().unwrap();
        let fd = tmp.path().join("fd");

        fs::create_dir(&fd).unwrap();

        let locks = tmp.path().join("thread-writer-locks");

        // Dangling links suffice. Neither a lock nor a rollout is read.
        for (n, target) in [
            locks.join(format!("{ROOT}.lock")),
            locks.join(format!("{ROOT}.lock")),
            tmp.path().join(format!("{CHILD}.lock")),
            locks.join(format!("{OTHER}.jsonl")),
            locks.join("not-a-uuid.lock"),
            locks.join("01a2884f-927f-7ea3-a078-86243....lock"),
        ]
        .iter()
        .enumerate()
        {
            symlink(target, fd.join(n.to_string())).unwrap();
        }

        let process = File::open(tmp.path()).unwrap();

        assert_eq!(owned(&process, &locks), Some(BTreeSet::from([ROOT.to_owned()])));
    }

    #[test]
    fn selection_needs_a_unique_live_match_and_only_opaque_slots_leave_the_bridge() {
        let mut events = Events::default();

        let row = |id: &str| Row {
            thread: id.into(),
            parent: (id == CHILD).then(|| ROOT.to_owned()),
            title: String::new(),
            model: (id == CHILD).then(|| "gpt-6.3-astra".into()),
            loaded: true,
            turn: Some("private".into()),
            activity: "think",
        };

        let feed = |events: &Events| events.summary().unwrap()["workers"].clone();

        events.roster.update(Some(vec![row(ROOT), row(CHILD), row(OTHER)]), &[], "idle");
        events.observe(b"codex | Working | 01a2884f-927f-7ea3-a078-86243...");

        assert!(!events.select_worker("1") && !events.select_worker("2"));

        events.observe(b"codex | Waiting | 01a2884f-927f-7ea3-a078-90000...");

        assert_eq!(
            feed(&events),
            json!([
                {"id":"1","parent":"","activity":"think","serial":1,"selected":false},
                {"id":"2","parent":"1","activity":"think","serial":1,"selected":false,
                    "model":"gpt-6.3-astra","harness":"codex"},
                {"id":"3","parent":"","activity":"command","serial":2,"selected":true},
            ])
        );

        assert!(events.select_worker("3"));

        let mut child_only = Roster::default();

        child_only.update(Some(vec![row(CHILD)]), &[], "idle");

        let child_summary = child_only.summary().unwrap();

        assert_eq!(child_summary[0]["parent"], "");
        assert_eq!(child_summary[0]["subagent"], true);

        for invalid in ["", "0", "03", "3 ", OTHER] {
            assert!(!events.select_worker(invalid));
        }

        events.observe(format!("codex | Working | {CHILD}").as_bytes());

        assert!(events.select_worker("2") && !events.select_worker("3"));

        for invalid in [
            "codex | Working | 01a2884f-927f-7ea3-a078-9000...",
            "codex | Ready | 01a2884f-927f-7ea3-a078-90000...extra",
            "anything | Ready | 01a2884f-927f-7ea3-a078-90000...",
        ] {

            events.observe(invalid.as_bytes());

            assert!(!events.select_worker("3"));

        }

        events.roster.update(Some(vec![row(OTHER)]), &[], "idle");

        assert_eq!(feed(&events)[0]["id"], "3");

        events.roster.update(Some(vec![row(ROOT)]), &[], "idle");
        events.observe(b"codex | Working | 01a2884f-927f-7ea3-a078-86243...");

        assert!(events.select_worker("1"));
    }

    #[test]
    fn only_observed_turns_finish_and_another_writer_cannot_extend_a_visit() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path();

        let mut watch = Watch {
            since: 10,
            ..Watch::default()
        };

        let ids = BTreeSet::from(["a".into(), "b".into(), "c".into()]);

        assert_eq!(watch.read(path, &ids), None);

        assert!(!path.join("state_5.sqlite").exists());

        // The fixture contains only thread metadata and turn states.
        let state = Connection::open(path.join("state_5.sqlite")).unwrap();

        state
            .execute_batch(
                "
            CREATE TABLE threads(id,archived,name,title,model);
            CREATE TABLE thread_spawn_edges(parent_thread_id,child_thread_id);
            INSERT INTO threads VALUES ('a',0,'Ferry map','Old name','gpt-6.3-astra'),
                ('b',0,NULL,'Lantern supplies','gpt-6.2-sol'),('c',0,NULL,NULL,NULL),
                ('foreign',0,NULL,'Other terminal','unobserved-model');
            INSERT INTO thread_spawn_edges VALUES ('a','b'),('a','foreign');",
            )
            .unwrap();

        let history = Connection::open(path.join("thread_history_1.sqlite")).unwrap();

        history
            .execute_batch(
                "
            CREATE TABLE thread_turns(thread_id,turn_id,status,started_at,rollout_ordinal);
            INSERT INTO thread_turns VALUES ('a','one','inProgress',10,1),
                ('b','two','inProgress',11,1),('c','old','completed',11,1),
                ('foreign','other','inProgress',12,1);",
            )
            .unwrap();

        assert_eq!(watch.read(path, &ids), Some(true));

        assert!(watch.state.as_ref().unwrap().is_readonly("main").unwrap());
        assert!(watch.history.as_ref().unwrap().is_readonly("main").unwrap());

        assert_eq!(watch.previous.len(), 3);
        assert_eq!(watch.previous[0].title, "Ferry map");
        assert_eq!(watch.previous[1].title, "Lantern supplies");
        assert_eq!(watch.previous[0].model.as_deref(), Some("gpt-6.3-astra"));
        assert_eq!(watch.previous[1].model.as_deref(), Some("gpt-6.2-sol"));

        assert!(watch.previous[2].model.is_none());
        assert!(watch.previous[2].title.is_empty());

        assert_eq!(watch.previous[1].parent.as_deref(), Some("a"));
        assert_eq!(watch.previous[2].activity, "idle");
        assert_eq!(watch.read(path, &ids), Some(false));

        history
            .execute_batch(
                "UPDATE thread_turns SET status='completed' WHERE thread_id='a';
            UPDATE thread_turns SET status='failed' WHERE thread_id='b';",
            )
            .unwrap();

        let owned = BTreeSet::from(["b".into()]);

        assert_eq!(watch.read(path, &owned), Some(true));
        assert_eq!(watch.previous[0].activity, "failed");
        assert_eq!(watch.previous[1].activity, "done");

        assert!(!watch.previous[1].loaded);

        history
            .execute_batch("INSERT INTO thread_turns VALUES ('a','another','inProgress',14,2);")
            .unwrap();

        assert_eq!(watch.read(path, &owned), Some(false));
        assert_eq!(watch.previous[1].turn.as_deref(), Some("one"));

        state.execute_batch("UPDATE threads SET archived=1 WHERE id='a';").unwrap();
        history
            .execute_batch("INSERT INTO thread_turns VALUES ('b','again','inProgress',15,2);")
            .unwrap();

        assert_eq!(watch.read(path, &owned), Some(true));
        assert_eq!(watch.previous.len(), 1);
        assert_eq!(watch.previous[0].activity, "think");

        history
            .execute_batch("UPDATE thread_turns SET status='interrupted' WHERE turn_id='again';")
            .unwrap();

        assert_eq!(watch.read(path, &owned), Some(true));
        assert_eq!(watch.previous[0].activity, "idle");
    }
}

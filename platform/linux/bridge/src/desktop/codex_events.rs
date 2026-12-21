//! Codex 0.177.4 publishes the foreground thread in its terminal title.
//! A private CLI process owns writer locks for its background work as well.
//! Never parse terminal output, open a rollout or forward a terminal title or UUID.
#[path = "codex_threads.rs"]
mod threads;
use rustix::fs::{Access, AtFlags, CWD, accessat};
use serde_json::{Value, json};
use std::{
    borrow::Cow,
    ffi::OsStr,
    path::{Path, PathBuf},
};

// Keep in sync with platform/linux/install-agents.sh. Don't change launches for a
// different CLI, local wrapper, or an ambiguous relative PATH entry.
const MANAGED: &str = ".local/opt/puffin/codex-0.177.4/bin/codex";

fn managed(home: &Path, search: &OsStr) -> bool {
    for dir in std::env::split_paths(search) {
        if !dir.is_absolute() {
            return false;
        }
        let path = dir.join("codex");
        if path.is_file() {
            return accessat(CWD, &path, Access::EXEC_OK, AtFlags::EACCESS).is_ok()
                && path.canonicalize().is_ok_and(|p| p == home.join(MANAGED));
        }
    }
    false
}

pub(super) fn configure(
    kind: &str,
    home: &Path,
    args: &mut Cow<'_, [&'static str]>,
) -> Option<Events> {
    if kind != "codex"
        || !(args.ends_with(&["--execute", "codex"]) || args.ends_with(&["--", "codex"]))
    {
        return None;
    }
    configure_terminal(
        args,
        home,
        &std::env::var_os("PATH")?,
        &std::env::var_os("PUFFIN_CODEX_EVENTS")?,
    )
}

fn configure_terminal(
    args: &mut Cow<'_, [&'static str]>,
    home: &Path,
    search: &OsStr,
    enabled: &OsStr,
) -> Option<Events> {
    if enabled != "1" || !managed(home, search) {
        return None;
    }
    // A held terminal retains its last title indefinitely after a CLI crash.
    // Follow the agent's lifetime, and remove the locale-dependent prefix.
    let args = args.to_mut();
    args.retain(|s| *s != "--hold");
    if args.ends_with(&["--execute", "codex"]) {
        args.insert(0, "--dynamic-title-mode=replace");
    }
    // A shared daemon could own threads belonging to other terminals.
    args.extend([
        "--no-daemon",
        "-c",
        r#"tui.terminal_title=["app-name","status","thread-id"]"#,
    ]);
    Some(Events {
        home: home.into(),
        ..Events::default()
    })
}

#[derive(Default)]
pub(super) struct Events {
    activity: Option<&'static str>,
    serial: u64,
    home: PathBuf,
    monitor: Option<threads::Monitor>,
    roster: threads::Roster,
}

fn status(title: &[u8]) -> Option<(&'static str, &[u8])> {
    let field = std::str::from_utf8(title.strip_prefix(b"codex | ")?).ok()?;
    let (state, prefix) = match field.split_once(" | ") {
        Some((state, id)) => (state, threads::prefix(id)?),
        None => (field, &[][..]),
    };
    // StatuslineStateRunState reports background terminal waits. It
    // conveys neither a request for user input nor a successful completion.
    let activity = match state {
        "Working" | "Thinking" => "think",
        "Waiting" => "command",
        "Starting" | "Ready" => "idle",
        _ => return None,
    };
    Some((activity, prefix))
}

impl Events {
    pub(super) fn started(&mut self, terminal: u32) {
        self.monitor = threads::Monitor::start(&self.home, terminal);
    }

    pub(super) fn observe(&mut self, title: &[u8]) {
        let (next, prefix) = match status(title) {
            Some(state) => state,
            None if self.activity.is_some() => ("idle", &[][..]),
            None => return,
        };
        let rows = self.monitor.as_ref().and_then(threads::Monitor::take);
        self.roster.update(rows, prefix, next);
        if self.activity != Some(next) {
            self.activity = Some(next);
            self.serial += 1;
        }
    }

    pub(super) fn summary(&self) -> Option<Value> {
        let mut feed = json!({"activity":self.activity?, "serial":self.serial});
        if let Some(workers) = self.roster.summary() {
            feed["workers"] = workers;
        }
        Some(feed)
    }

    // There is no thread-switch API in the managed TUI. Never type into a
    // terminal that could be accepting a prompt or permission response.
    #[cfg(any(feature = "godot", test))]
    pub(super) fn select_worker(&self, id: &str) -> bool {
        self.roster.selected(id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        fs,
        os::unix::fs::{PermissionsExt, symlink},
    };

    #[test]
    fn only_observe_installed_cli_at_front_of_path() {
        let tmp = tempfile::tempdir().unwrap();
        let home = tmp.path();
        let binary = home.join(MANAGED);
        fs::create_dir_all(binary.parent().unwrap()).unwrap();
        fs::write(&binary, []).unwrap();
        let bin = home.join(".local/bin");
        fs::create_dir(&bin).unwrap();
        symlink(&binary, bin.join("codex")).unwrap();
        assert!(!managed(home, bin.as_os_str()));
        fs::set_permissions(&binary, fs::Permissions::from_mode(0o700)).unwrap();
        assert!(managed(home, bin.as_os_str()));
        let (_, original, ..) = super::super::application("codex").unwrap();
        let mut args = Cow::Borrowed(original);
        assert!(configure_terminal(&mut args, home, bin.as_os_str(), OsStr::new("0")).is_none());
        assert_eq!(args.as_ref(), original);
        assert!(args.contains(&"--hold"));
        let shadow = home.join("shadow");
        fs::create_dir(&shadow).unwrap();
        symlink("/usr/bin/true", shadow.join("codex")).unwrap();
        for earlier in [Path::new(""), Path::new("."), &shadow] {
            let search = std::env::join_paths([earlier, &bin]).unwrap();
            assert!(configure_terminal(&mut args, home, &search, OsStr::new("1")).is_none());
            assert_eq!(args.as_ref(), original);
        }
        let mut foot = Cow::Borrowed(&["--hold", "--", "codex"][..]);
        assert!(configure_terminal(&mut foot, home, bin.as_os_str(), OsStr::new("1")).is_some());
        assert_eq!(
            foot.as_ref(),
            &[
                "--",
                "codex",
                "--no-daemon",
                "-c",
                r#"tui.terminal_title=["app-name","status","thread-id"]"#
            ]
        );
        assert!(configure_terminal(&mut args, home, bin.as_os_str(), OsStr::new("1")).is_some());
        assert_eq!(
            args.as_ref(),
            &[
                "--dynamic-title-mode=replace",
                "--disable-server",
                "--execute",
                "codex",
                "--no-daemon",
                "-c",
                r#"tui.terminal_title=["app-name","status","thread-id"]"#,
            ]
        );
    }

    #[test]
    fn snapshots_only_publish_known_activity_changes() {
        let mut a = Events::default();
        let mut b = Events::default();
        for bad in [
            b"Working".as_slice(),
            b"codex | Working [other]",
            b"a | codex | Ready",
            b"\xff",
        ] {
            a.observe(bad);
            assert_eq!(a.summary(), None);
        }
        b.observe(b"codex | Working");
        for (title, activity, serial) in [
            ("codex | Starting", "idle", 1),
            ("codex | Ready", "idle", 1),
            ("codex | Thinking", "think", 2),
            ("codex | Working", "think", 2),
            ("codex | Waiting", "command", 3),
            ("codex | Working", "think", 4),
            ("other title", "idle", 5),
            ("", "idle", 5),
        ] {
            a.observe(title.as_bytes());
            assert_eq!(
                a.summary(),
                Some(json!({"activity":activity,"serial":serial}))
            );
            assert_eq!(b.summary(), Some(json!({"activity":"think","serial":1})));
        }
    }

    #[test]
    #[ignore = "Private Linux namespaces, Xfce, prepared Wayland compositor and managed Codex 0.177.4"]
    fn codex_tui_loopback() {
        use std::{
            process::Command,
            time::{Duration, Instant},
        };
        if std::env::var_os("PUFFIN_CODEX_LOOPBACK").is_none() {
            let temp = tempfile::tempdir().unwrap();
            let home = dirs::home_dir().unwrap();
            let fixture = Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("../../../tests/linux/codex_tui_loopback.py");
            let library = std::env::var_os("PUFFIN_COMPOSITOR_LIBRARY")
                .map(std::path::PathBuf::from)
                .unwrap_or_else(|| home.join(".cache/puffin/compositor/libpuffin_wayland.so"));
            let status = Command::new("/usr/bin/unshare")
                .args([
                    "--user",
                    "--map-root-user",
                    "--net",
                    "--pid",
                    "--fork",
                    "--mount-proc",
                    "--kill-child",
                    "/usr/bin/python3",
                    "-I",
                    "-B",
                ])
                .arg(fixture)
                .arg(home.join(MANAGED))
                .arg(MANAGED)
                .arg(library)
                .arg(std::env::current_exe().unwrap())
                .env_clear()
                .current_dir(temp.path())
                .status()
                .unwrap();
            assert!(status.success());
            return;
        }
        let project = std::env::current_dir().unwrap();
        assert_eq!(
            dirs::home_dir().unwrap(),
            project.parent().unwrap().join("home")
        );
        assert_eq!(
            fs::read_to_string("/proc/net/dev")
                .unwrap()
                .lines()
                .skip(2)
                .map(|s| s.split(':').next().unwrap().trim())
                .collect::<Vec<_>>(),
            ["lo"]
        );

        let mut desk = super::super::Desktop::default();
        let request = json!({"kind":"codex","folder":project,"computer":"test"});
        let launch = desk.command(0, "launch", -1, &request.to_string()).unwrap();
        let token = launch["token"].as_str().unwrap();
        desk.command(0, "bind", 0, token).unwrap();
        let start = Instant::now();
        let mut typed = None;
        let mut submitted = false;
        let mut detached = false;
        let mut concurrent = false;
        let mut finished = false;
        let mut seen = Vec::new();
        let mut serial = 0;
        while start.elapsed() < Duration::from_secs(18) {
            std::thread::sleep(Duration::from_millis(12));
            // Drive Wayland without retrieving or inspecting any terminal frame.
            let key = if detached {
                desk.command(0, "pump", -1, "").unwrap();
                "detached_agents"
            } else {
                desk.client(0).unwrap().poll();
                "monitors"
            };
            let info = desk.command(0, "info", -1, "").unwrap();
            let window = &info[key][0];
            assert_eq!(window["token"], token);
            assert_eq!(window["title"], "Codex");
            let feed = &window["agent_activity"];
            if let Some(id) = feed["serial"].as_u64().filter(|id| *id > serial) {
                serial = id;
                let activity = feed["activity"].as_str().unwrap();
                println!("Wayland Codex {id} {activity}");
                seen.push(activity.to_owned());
            }
            if typed.is_none()
                && feed["activity"] == "idle"
                && start.elapsed() > Duration::from_secs(2)
            {
                desk.command(0, "focus", 0, "").unwrap();
                for key in [65, 66, 67] {
                    for down in [true, false] {
                        assert!(desk.key(0, key, 0, down, 0, false));
                    }
                }
                typed = Some(Instant::now());
            }
            if !submitted && typed.is_some_and(|at| at.elapsed() > Duration::from_millis(450)) {
                for down in [true, false] {
                    assert!(desk.key(0, 13, 0, down, 0, false));
                }
                submitted = true;
            }
            if !detached && submitted && feed["activity"] == "think" {
                desk.command(0, "release", 0, "").unwrap();
                detached = true;
            } else if detached
                && let Some(workers) = feed["workers"].as_array()
                && workers.len() == 2
            {
                assert_eq!(feed.as_object().unwrap().len(), 3);
                assert_eq!(workers[0]["id"], "1");
                assert_eq!(workers[0]["parent"], "");
                assert_eq!(workers[0]["selected"], true);
                assert_eq!(workers[1]["id"], "2");
                assert_eq!(workers[1]["selected"], false);
                // The writer lock can precede the spawn edge by one poll.
                concurrent |=
                    workers[1]["parent"] == "1" && workers.iter().all(|w| w["activity"] == "think");
                if feed["activity"] == "idle" && workers.iter().all(|w| w["activity"] == "done") {
                    assert_eq!(workers[1]["parent"], "1");
                    let restored = desk.command(0, "bind", 4, token).unwrap();
                    assert_eq!(restored["agent_activity"], *feed);
                    let codex = desk.client(4).unwrap().codex.as_ref().unwrap();
                    assert!(codex.select_worker("1"));
                    assert!(!codex.select_worker("2"));
                    finished = true;
                    break;
                }
            }
        }
        assert_eq!(seen, ["idle", "think", "idle"]);
        assert!(
            concurrent && finished,
            "expected overlapping turns and two independent replies"
        );

        // Exercise /new in this fixture only. The previous replies stay
        // attached to their original slots when the foreground changes.
        desk.command(0, "focus", 4, "").unwrap();
        for (keys, expected) in [
            (&[191, 78, 69, 87][..], "idle"),
            (&[65, 66, 67][..], "done"),
        ] {
            for key in keys {
                for down in [true, false] {
                    assert!(desk.key(4, *key, 0, down, 0, false));
                }
            }
            let typed = Instant::now();
            let mut submitted = false;
            loop {
                assert!(
                    start.elapsed() < Duration::from_secs(20),
                    "expected another conversation"
                );
                std::thread::sleep(Duration::from_millis(12));
                if !submitted && typed.elapsed() > Duration::from_millis(450) {
                    for down in [true, false] {
                        assert!(desk.key(4, 13, 0, down, 0, false));
                    }
                    submitted = true;
                }
                let client = desk.client(4).unwrap();
                client.poll();
                let codex = client.codex.as_ref().unwrap();
                let feed = codex.summary().unwrap();
                if submitted
                    && codex.select_worker("3")
                    && feed["workers"][2]["activity"] == expected
                {
                    assert_eq!(feed["workers"][2]["parent"], "");
                    for i in 0..2 {
                        assert_eq!(feed["workers"][i]["selected"], false);
                        assert_eq!(feed["workers"][i]["activity"], "done");
                    }
                    break;
                }
            }
        }
        desk.command(0, "shutdown", -1, "").unwrap();
    }
}

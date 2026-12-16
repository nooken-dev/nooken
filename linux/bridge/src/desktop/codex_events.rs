//! Codex 0.177.4 exposes its run state through a configurable terminal title.
//! Ask only this invocation to publish a fixed title. Never parse a terminal
//! stream, inspect a conversation, install hooks or forward arbitrary titles.
use rustix::fs::{Access, AtFlags, CWD, accessat};
use serde_json::{Value, json};
use std::{borrow::Cow, ffi::OsStr, path::Path};

// Keep in sync with linux/install-agents.sh. Don't change launches for a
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
    args.extend(["-c", r#"tui.terminal_title=["app-name","status"]"#]);
    Some(Events::default())
}

#[derive(Default)]
pub(super) struct Events {
    activity: Option<&'static str>,
    serial: u64,
}

impl Events {
    pub(super) fn observe(&mut self, title: &[u8]) {
        // Codex StatuslineStateRunState only knows about background terminal
        // waits. It conveys neither a request for user input nor success.
        let next = match title {
            b"codex | Working" | b"codex | Thinking" => "think",
            b"codex | Waiting" => "command",
            b"codex | Ready" | b"codex | Starting" => "idle",
            _ if self.activity.is_some() => "idle",
            _ => return,
        };
        if self.activity != Some(next) {
            self.activity = Some(next);
            self.serial += 1;
        }
    }

    pub(super) fn summary(&self) -> Option<Value> {
        Some(json!({"activity":self.activity?, "serial":self.serial}))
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
                "-c",
                r#"tui.terminal_title=["app-name","status"]"#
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
                "-c",
                r#"tui.terminal_title=["app-name","status"]"#,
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
            let fixture = Path::new(env!("CARGO_MANIFEST_DIR")).join("../qa/codex_tui_loopback.py");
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
                assert_eq!(feed.as_object().unwrap().len(), 2);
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
            } else if detached && feed["activity"] == "idle" {
                let restored = desk.command(0, "bind", 4, token).unwrap();
                assert_eq!(restored["agent_activity"], *feed);
                break;
            }
        }
        desk.command(0, "shutdown", -1, "").unwrap();
        assert_eq!(seen, ["idle", "think", "idle"]);
    }
}

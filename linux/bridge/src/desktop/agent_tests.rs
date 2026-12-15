use super::*;
use std::{io::Write, os::unix::fs::PermissionsExt};

fn command() -> Command {
    Command::new("xfce4-terminal")
}

fn configured(command: &Command, name: &str) -> Option<String> {
    command
        .get_envs()
        .find(|(key, _)| *key == name)
        .and_then(|(_, value)| value?.to_str())
        .map(str::to_owned)
}

#[test]
fn agent_token_is_scoped_to_the_launch_without_arguments() {
    for kind in [
        "t3",
        "codex",
        "opencode",
        "firefox",
        "editor",
        "terminal",
        "calculator",
    ] {
        let mut cmd = command();
        cmd.env("PUFFIN_CLIENT_TOKEN", "inherited");
        identify(&mut cmd, kind, "specific");
        let expected = matches!(kind, "opencode" | "codex" | "t3").then_some("specific");
        assert_eq!(configured(&cmd, "PUFFIN_CLIENT_TOKEN").as_deref(), expected);
        assert_eq!(cmd.get_args().count(), 0);
    }
}

#[test]
fn only_use_the_release_with_the_expected_plugin_protocol() {
    let home = tempfile::tempdir().unwrap();
    let base = home.path();
    let bin = base.join(".local/bin");
    let probes = base.join("overrides");
    fs::create_dir_all(&bin).unwrap();
    fs::create_dir_all(&probes).unwrap();
    let installed = base.join(MANAGED);
    fs::create_dir_all(installed.parent().unwrap()).unwrap();
    fs::write(&installed, "").unwrap();
    fs::write(probes.join("opencode"), "").unwrap();
    std::os::unix::fs::symlink(&installed, bin.join("opencode")).unwrap();
    let search = std::env::join_paths([&probes, &bin]).unwrap();
    assert!(!managed(base, &search));
    let search = std::env::join_paths([&bin, &probes]).unwrap();
    assert!(!managed(base, &search));
    fs::set_permissions(&installed, fs::Permissions::from_mode(0o700)).unwrap();
    assert!(managed(base, &search));
    assert!(!managed(base, std::ffi::OsStr::new("relative/bin")));
}

#[test]
fn activity_is_private_nonblocking_and_per_client() {
    let runtime = tempfile::tempdir().unwrap();
    let mut cmd = command();
    let mut one = Activity::install(&mut cmd, runtime.path()).unwrap();
    let mut two = Activity::install(&mut command(), runtime.path()).unwrap();
    let home = one._files.0.clone();
    assert_ne!(home, two._files.0);
    assert_eq!(
        fs::metadata(&home).unwrap().permissions().mode() & 0o777,
        0o700
    );
    assert_eq!(cmd.get_args().collect::<Vec<_>>(), ["--standalone"]);
    let config = configured(&cmd, "OPENCODE_CONFIG_CONTENT").unwrap();
    assert_eq!(
        serde_json::from_str::<Value>(&config).unwrap(),
        json!({"plugins":[home.join("plugin")]})
    );
    one.poll();
    assert_eq!(one.summary(), None);
    let mut writer = fs::OpenOptions::new()
        .write(true)
        .open(home.join("events"))
        .unwrap();
    writer.write_all(b"\0\xFF").unwrap();
    one.poll();
    assert_eq!(one.summary(), None);
    writer.write_all(b"TSR").unwrap();
    one.poll();
    let summary = one.summary().unwrap();
    assert_eq!(summary["activity"], "read");
    assert_eq!(summary["serial"], 3);
    assert_eq!(summary["recent"], json!(["think", "search", "read"]));
    two.poll();
    assert_eq!(two.summary(), None);
    writer.write_all(b"?").unwrap();
    one.poll();
    one.poll();
    assert_eq!(one.summary().unwrap()["activity"], "question");
    assert_eq!(one.summary().unwrap()["serial"], 4);
    drop(writer);
    one.poll();
    assert_eq!(one.summary().unwrap()["activity"], "idle");
    assert_eq!(one.summary().unwrap()["serial"], 5);
    drop(one);
    assert!(!home.exists());
    drop(two);
    assert_eq!(fs::read_dir(runtime.path()).unwrap().count(), 0);
}

#[test]
fn closing_after_completion_keeps_one_terminal_event() {
    let runtime = tempfile::tempdir().unwrap();
    let mut state = Activity::install(&mut command(), runtime.path()).unwrap();
    let mut writer = fs::OpenOptions::new()
        .write(true)
        .open(state._files.0.join("events"))
        .unwrap();
    writer.write_all(b"CD").unwrap();
    drop(writer);
    state.poll();
    state.poll();
    assert_eq!(
        state.summary(),
        Some(json!({"activity":"done","serial":2,"recent":["command","done"]}))
    );
    let mut cmd = command();
    assert!(Activity::install(&mut cmd, Path::new("bad/path")).is_err());
    assert_eq!(cmd.get_args().count(), 0);
    assert!(configured(&cmd, "OPENCODE_CONFIG_CONTENT").is_none());
}

#[test]
#[ignore = "Linux network namespace and prepared Wayland compositor, Xfce and OpenCode v2.5.1"]
fn opencode_loopback() {
    if std::env::var_os("PUFFIN_OPENCODE_LOOPBACK").is_none() {
        let tmp = tempfile::tempdir().unwrap();
        let home = dirs::home_dir().unwrap();
        let fixture = Path::new(env!("CARGO_MANIFEST_DIR")).join("../qa/opencode_loopback.py");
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
            .arg(home.join(".cache/puffin/compositor/libpuffin_wayland.so"))
            .arg(std::env::current_exe().unwrap())
            .env_clear()
            .current_dir(tmp.path())
            .status()
            .unwrap();
        assert!(status.success());
        return;
    }

    // Only the isolated child may type here. The fake provider is the sole
    // reachable network service and the compositor owns its own keyboard.
    let cwd = std::env::current_dir().unwrap();
    assert_eq!(
        dirs::home_dir().unwrap(),
        cwd.parent().unwrap().join("home")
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
    let request = json!({"kind":"opencode","folder":cwd,"computer":"testing"});
    let token = desk.command(0, "launch", -1, &request.to_string()).unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    let mut slot = 0;
    desk.command(0, "bind", slot, &token).unwrap();
    let tap = |desk: &mut super::super::Desktop, slot: i64, key: i32| {
        for down in [true, false] {
            assert!(desk.key(slot, key, 0, down, 0, false));
        }
    };
    use std::time::{Duration, Instant};
    let started = Instant::now();
    let mut sent = false;
    let mut wait = None;
    let mut seen = Vec::new();
    let mut serial = 0;
    while started.elapsed() < Duration::from_secs(38) {
        std::thread::sleep(Duration::from_millis(12));
        let _ = desk.changed(slot);
        let snapshot = desk.command(0, "info", -1, "").unwrap();
        let window = &snapshot["monitors"][0];
        assert_eq!(window["token"], token);
        assert!(!window["title"].as_str().unwrap().contains(&token));
        assert!(window["state"] != "closed" && window["state"] != "error");
        if !sent && window["state"] == "live" && started.elapsed() > Duration::from_secs(3) {
            desk.command(0, "focus", slot, "").unwrap();
            for key in [65, 66, 67, 13] {
                tap(&mut desk, slot, key)
            }
            sent = true;
        }
        let feed = &window["agent_activity"];
        if let Some(seq) = feed["serial"].as_u64().filter(|v| *v > serial) {
            assert_eq!(feed.as_object().unwrap().len(), 3);
            assert!(feed["recent"].as_array().unwrap().len() <= 8);
            let activity = feed["activity"].as_str().unwrap().to_owned();
            println!("Wayland OpenCode {seq} {activity}");
            serial = seq;
            seen.push(activity);
            match seen.last().unwrap().as_str() {
                "question" => {
                    // The user detached the terminal while the agent waited.
                    desk.command(0, "release", slot, "").unwrap();
                    let list = desk.command(0, "list", -1, "").unwrap();
                    assert_eq!(list["windows"][0]["agent_activity"], *feed);
                    let hidden = desk.command(0, "info", -1, "").unwrap();
                    assert_eq!(hidden["detached_agents"][0]["agent_activity"], *feed);
                    slot = 3;
                    desk.command(0, "bind", slot, &token).unwrap();
                    desk.command(0, "focus", slot, "").unwrap();
                    wait = Some(Instant::now());
                }
                "done" | "failed" => break,
                _ => (),
            }
        }
        if let Some(asked) = wait
            && asked.elapsed() > Duration::from_millis(550)
        {
            assert_eq!(feed["activity"], "question");
            tap(&mut desk, slot, 13);
            wait = None;
        }
    }
    let mut observed = seen.iter();
    for expected in [
        "think", "search", "read", "command", "edit", "question", "reply", "done",
    ] {
        assert!(
            observed.any(|s| s == expected),
            "missing {expected} from {seen:?}"
        );
    }
    desk.command(0, "shutdown", slot, "").unwrap();
}

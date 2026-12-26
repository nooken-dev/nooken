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
    for kind in ["t3", "codex", "claude", "opencode", "firefox", "editor", "terminal", "calculator"] {

        let mut cmd = command();

        cmd.env("PUFFIN_CLIENT_TOKEN", "inherited");
        identify(&mut cmd, kind, "specific");

        let expected = matches!(kind, "opencode" | "codex" | "t3" | "claude").then_some("specific");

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
    let home = one.files.0.clone();

    assert_ne!(home, two.files.0);

    assert_eq!(fs::metadata(&home).unwrap().permissions().mode() & 0o777, 0o700);
    assert_eq!(cmd.get_args().collect::<Vec<_>>(), ["--standalone"]);

    let config = configured(&cmd, "OPENCODE_CONFIG_CONTENT").unwrap();

    assert_eq!(
        serde_json::from_str::<Value>(&config).unwrap(),
        json!({"plugins":[home.join("plugin")]})
    );

    let adapter = home.join("plugin/server.js");

    attach_mcp(&mut cmd, &adapter);

    let config: Value = serde_json::from_str(&configured(&cmd, "OPENCODE_CONFIG_CONTENT").unwrap()).unwrap();

    assert_eq!(config["plugins"], json!([home.join("plugin")]));
    assert_eq!(config["mcp"]["puffin-bay"]["command"], json!(["/bin/bash", adapter]));

    one.poll();

    assert_eq!(one.summary(), None);

    let mut writer = fs::OpenOptions::new().write(true).open(home.join("events")).unwrap();

    writer.write_all(b"\0\xFF\nR 0 0 0\nZ 9 1 0\n").unwrap();
    writer.write_all(&[b'T'; 256]).unwrap();
    writer.write_all(b"\n").unwrap();
    one.poll();

    assert_eq!(one.summary(), None);

    writer.write_all(b"T 1 0 1\nS 1 0 1\nR 1 0").unwrap();
    one.poll();

    assert_eq!(one.summary().unwrap()["activity"], "search");

    writer.write_all(b" 1\n").unwrap();
    one.poll();

    let summary = one.summary().unwrap();

    assert_eq!(summary["activity"], "read");
    assert_eq!(summary["serial"], 3);
    assert_eq!(summary["recent"], json!(["think", "search", "read"]));

    two.poll();

    assert_eq!(two.summary(), None);

    writer.write_all(b"? 1 0 1\n").unwrap();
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
fn permission_replies_are_bound_to_a_live_worker_and_request() {
    let runtime = tempfile::tempdir().unwrap();
    let mut state = Activity::install(&mut command(), runtime.path()).unwrap();
    let mut events = fs::OpenOptions::new().write(true).open(state.files.0.join("events")).unwrap();
    let mut replies = fs::OpenOptions::new()
        .read(true)
        .custom_flags(FIFO_FLAGS)
        .open(state.files.0.join("permission"))
        .unwrap();

    events
        .write_all(b"? 1 0 1 [\"Ferry map\",[36,\"read\\nlocal.txt\"]]\n? 2 0 2\n")
        .unwrap();
    state.poll();

    assert_eq!(
        state.summary().unwrap()["workers"][0]["permission"],
        json!({"request":"36","prompt":"read\nlocal.txt"})
    );
    assert_eq!(state.summary().unwrap()["workers"][0]["title"], "Ferry map");

    assert!(!state.answer_permission("2", "36", true));
    assert!(!state.answer_permission("1", "035", true));
    assert!(state.answer_permission("1", "36", true));

    let mut wire = [0; 12];

    replies.read_exact(&mut wire).unwrap();

    assert_eq!(wire, [1, 0, 0, 0, 36, 0, 0, 0, 1, 0, 0, 0]);

    events.write_all(b"? 1 0 1 [\"Ferry map\",[37,\"read\\nanother.txt\"]]\n").unwrap();
    state.poll();

    assert!(!state.answer_permission("1", "36", true));
    assert!(state.answer_permission("1", "37", false));

    replies.read_exact(&mut wire).unwrap();

    assert_eq!(wire, [1, 0, 0, 0, 37, 0, 0, 0, 2, 0, 0, 0]);

    drop(events);
    state.poll();

    assert!(!state.answer_permission("1", "37", true));
    assert!(state.summary().unwrap()["workers"][0]["permission"].is_null());
}

#[test]
fn parallel_tabs_and_child_keep_independent_histories_and_routes() {
    let runtime = tempfile::tempdir().unwrap();
    let mut state = Activity::install(&mut command(), runtime.path()).unwrap();
    let mut writer = fs::OpenOptions::new().write(true).open(state.files.0.join("events")).unwrap();

    writer
        .write_all(
            b"H 1 0 1\nH 2 0 2\nT 1 0 1\n\
              ? 1 0 1 [\"Ferry map\",null]\nR 2 0 2 [\"Lantern supplies\",null]\n\
              E 3 1 0\n@ 3 0 0\n",
        )
        .unwrap();
    state.poll();

    let feed = state.summary().unwrap();

    assert_eq!(feed["activity"], "question");

    let workers = &feed["workers"];

    assert_eq!(workers.as_array().unwrap().len(), 3);
    assert_eq!(workers[0]["recent"], json!(["ready", "think", "question"]));
    assert_eq!(workers[1]["recent"], json!(["ready", "read"]));
    assert_eq!(workers[2]["recent"], json!(["edit"]));
    assert_eq!(workers[2]["parent"], "1");
    assert_eq!(workers[0]["selected"], false);
    assert_eq!(workers[2]["selected"], true);
    assert_eq!(workers[0]["title"], "Ferry map");
    assert_eq!(workers[1]["title"], "Lantern supplies");

    writer.write_all(b"R 2 0 2 [\"Lantern inventory\",null]\n").unwrap();
    state.poll();

    let updated = state.summary().unwrap();

    assert_eq!(updated["workers"][1]["title"], "Lantern inventory");
    assert_eq!(updated["workers"][1]["serial"], workers[1]["serial"]);

    // A held terminal with no plugin listening cannot accept a request.
    assert!(!state.select_worker("1"));

    let mut requests = fs::OpenOptions::new()
        .read(true)
        .custom_flags(FIFO_FLAGS)
        .open(state.files.0.join("select"))
        .unwrap();

    for invalid in ["0", "01", "4", "1\n2", "-1", "ses_private"] {
        assert!(!state.select_worker(invalid));
    }

    assert!(state.select_worker("2"));

    let mut request = [0; 4];

    requests.read_exact(&mut request).unwrap();

    assert_eq!(u32::from_le_bytes(request), 2);
    // Sending a request is not evidence that the player saw this reply.
    assert_eq!(state.summary().unwrap(), updated);

    writer.write_all(b"@ 2 0 0\n? 1 0 2\nR 2 0 1\nD 2 0 1\nI 3 1 0\n").unwrap();
    state.poll();

    let feed = state.summary().unwrap();

    assert_eq!(feed["activity"], "question");

    let workers = &feed["workers"];

    assert_eq!(workers[0]["tab"], 2);
    assert_eq!(workers[0]["serial"], 3);
    assert_eq!(workers[1]["tab"], 1);
    assert_eq!(workers[1]["id"], "2");
    assert_eq!(workers[1]["selected"], true);
    assert_eq!(workers[1]["activity"], "done");
    assert_eq!(workers[2]["activity"], "idle");
    assert_eq!(workers[2]["selected"], false);

    assert!(!state.select_worker("3"));
    assert!(state.select_worker("2"));

    writer.write_all(b"@ 0 0 0\nT 1 0 2\nA 1 0 2\nD 1 0 2\nT 4 2 0\n").unwrap();
    state.poll();

    let feed = state.summary().unwrap();

    assert_eq!(feed["activity"], "think");

    let workers = &feed["workers"];

    assert_eq!(workers[1]["recent"], json!(["ready", "read", "done"]));
    assert_eq!(workers[1]["selected"], false);
    assert_eq!(workers[3]["id"], "4");
    assert_eq!(workers[3]["parent"], "2");

    drop(writer);
    state.poll();

    let feed = state.summary().unwrap();

    assert_eq!(feed["workers"][0]["activity"], "done");
    assert_eq!(feed["workers"][3]["activity"], "idle");
}

#[test]
fn model_updates_do_not_replay_an_opencode_action() {
    let runtime = tempfile::tempdir().unwrap();
    let mut state = Activity::install(&mut command(), runtime.path()).unwrap();
    let mut writer = fs::OpenOptions::new().write(true).open(state.files.0.join("events")).unwrap();

    writer
        .write_all(
            b"T 1 0 1 [\"Ferry map\",null,\"openai/gpt-6.3-astra\"]\n\
              T 2 1 0 [\"Read the map\",null,\"anthropic/claude-sonnet-4-6\"]\n",
        )
        .unwrap();
    state.poll();

    let feed = state.summary().unwrap();

    assert_eq!(feed["workers"][0]["model"], "openai/gpt-6.3-astra");
    assert_eq!(feed["workers"][1]["model"], "anthropic/claude-sonnet-4-6");
    assert_eq!(feed["workers"][1]["harness"], "opencode");

    writer.write_all(b"T 1 0 1 [\"Ferry map\",null,\"openai/gpt-6.2-sol\"]\n").unwrap();
    state.poll();

    let updated = state.summary().unwrap();

    assert_eq!(updated["workers"][0]["model"], "openai/gpt-6.2-sol");
    assert_eq!(updated["workers"][0]["serial"], feed["workers"][0]["serial"]);
    assert_eq!(updated["workers"][1], feed["workers"][1]);
}

#[test]
fn recent_actions_stay_bounded_for_each_session() {
    let runtime = tempfile::tempdir().unwrap();
    let mut state = Activity::install(&mut command(), runtime.path()).unwrap();
    let mut writer = fs::OpenOptions::new().write(true).open(state.files.0.join("events")).unwrap();

    writer.write_all(b"T 1 0 1\n? 1 0 1\n").unwrap();

    for _ in 0..40 {
        writer.write_all(b"S 2 0 2\nR 2 0 2\n").unwrap();
    }

    writer.write_all(b"F 2 0 2\n").unwrap();
    state.poll();

    let feed = state.summary().unwrap();

    assert_eq!(feed["recent"], json!(["think", "question"]));
    assert_eq!(feed["workers"][0]["recent"], feed["recent"]);
    assert_eq!(feed["workers"][1]["serial"], 81);
    assert_eq!(feed["workers"][1]["activity"], "failed");
    assert_eq!(feed["workers"][1]["recent"].as_array().unwrap().len(), 8);
}

#[test]
fn closing_after_completion_keeps_one_terminal_event() {
    let runtime = tempfile::tempdir().unwrap();
    let mut state = Activity::install(&mut command(), runtime.path()).unwrap();
    let mut writer = fs::OpenOptions::new().write(true).open(state.files.0.join("events")).unwrap();

    writer.write_all(b"C 1 0 1\nD 1 0 1\n").unwrap();
    drop(writer);
    state.poll();
    state.poll();

    assert_eq!(
        state.summary(),
        Some(json!({"activity":"done","serial":2,"recent":["command","done"],
            "workers":[{"id":"1","parent":"","tab":1,"selected":false,
                "activity":"done","serial":2,"recent":["command","done"]}]}))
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
        let fixture = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../tests/linux/opencode_loopback.py");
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
            .arg(
                std::env::var_os("PUFFIN_COMPOSITOR_LIBRARY")
                    .map(PathBuf::from)
                    .unwrap_or_else(|| home.join(".cache/puffin/compositor/libpuffin_wayland.so")),
            )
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

    assert_eq!(dirs::home_dir().unwrap(), cwd.parent().unwrap().join("home"));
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

    super::super::profiles::terminal_fixture(
        "testing",
        &cwd.parent().unwrap().join("config/opencode/opencode.json"),
        "config/opencode/opencode.json",
    );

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

            assert_eq!(feed.as_object().unwrap().len(), 4);
            assert_eq!(feed["workers"].as_array().unwrap().len(), 1);

            let worker = &feed["workers"][0];

            assert_eq!(worker["id"], "1");
            assert_eq!(worker["parent"], "");
            assert_eq!(worker["activity"], feed["activity"]);
            assert_eq!(worker["recent"], feed["recent"]);

            assert!(feed["recent"].as_array().unwrap().len() <= 8);

            let activity = feed["activity"].as_str().unwrap().to_owned();

            println!("Wayland OpenCode {seq} {activity}");

            serial = seq;
            seen.push(activity);

            match seen.last().unwrap().as_str() {
                "question" => {

                    assert_eq!(worker["selected"], true);
                    assert_eq!(worker["tab"], 1);
                    assert_eq!(worker["model"], "fixture/dummy");
                    assert_eq!(worker["harness"], "opencode");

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

    for expected in ["think", "search", "read", "command", "edit", "question", "reply", "done"] {
        assert!(observed.any(|s| s == expected), "missing {expected} from {seen:?}");
    }

    desk.command(0, "shutdown", slot, "").unwrap();
}

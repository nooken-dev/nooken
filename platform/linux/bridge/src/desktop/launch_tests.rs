use super::*;
use std::{fs, thread};

#[test]
fn chrome_compositing_requires_a_native_gpu_display() {
    let (exe, args, ..) = application("chrome").unwrap();

    let shared_memory = |native_gpu, dxg, marker: &str| {

        let mut command = Command::new(exe);

        chrome_environment(&mut command, native_gpu, dxg, |key| marker == key);
        command.args(args);

        assert!(!command.get_args().any(|arg| arg == "--disable-gpu"));

        command.get_args().any(|arg| arg == "--disable-gpu-compositing")

    };

    assert!(!shared_memory(true, false, ""));
    assert!(shared_memory(false, false, ""));
    assert!(shared_memory(true, true, ""));

    for marker in ["NOOKEN_WSLG", "WSL_DISTRO_NAME", "WSL_INTEROP", "LIBGL_ALWAYS_SOFTWARE"] {
        assert!(shared_memory(true, false, marker), "{marker}");
    }
}

#[test]
fn chrome_preserves_wayland_and_d3d12_webgl_on_wsl() {
    let mut command = Command::new("test");

    chrome_environment(&mut command, false, true, |_| false);

    let env = command.get_envs().collect::<BTreeMap<_, _>>();

    assert_eq!(env[OsStr::new("LIBGL_ALWAYS_SOFTWARE")], None);
    assert_eq!(env[OsStr::new("XDG_SESSION_TYPE")], Some(OsStr::new("wayland")));
    assert_eq!(env[OsStr::new("GALLIUM_DRIVER")], Some(OsStr::new("d3d12")));
}

#[test]
fn only_a_complete_private_display_pair_allows_x11() {
    for pair in [None, Some((&b":13"[..], &b""[..])), Some((b"", b"/cookie"))] {

        let mut cmd = Command::new("test");

        cmd.env("DISPLAY", ":0").env("XAUTHORITY", "/host").env("WAYLAND_SOCKET", "3");
        display_environment(&mut cmd, b"/private", pair, true);

        let configured = cmd.get_envs().collect::<BTreeMap<_, _>>();

        for key in ["DISPLAY", "XAUTHORITY", "WAYLAND_SOCKET"] {
            assert_eq!(configured[OsStr::new(key)], None);
        }

        assert_eq!(configured[OsStr::new("WAYLAND_DISPLAY")], Some(OsStr::new("/private")));
        assert_eq!(configured[OsStr::new("QT_QPA_PLATFORM")], Some(OsStr::new("wayland")));

    }

    for (prefer_x11, gtk, qt, session) in [(false, "wayland,x11", "wayland;xcb", "wayland"), (true, "x11", "xcb", "x11")] {

        let mut cmd = Command::new("test");

        cmd.env("XDG_SESSION_TYPE", "wayland");
        display_environment(&mut cmd, b"/private", Some((b":17", b"/cookie")), prefer_x11);

        let configured = cmd.get_envs().collect::<BTreeMap<_, _>>();

        for (key, value) in [
            ("DISPLAY", ":17"),
            ("XAUTHORITY", "/cookie"),
            ("GDK_BACKEND", gtk),
            ("QT_QPA_PLATFORM", qt),
            ("XDG_SESSION_TYPE", session),
            ("WAYLAND_DISPLAY", "/private"),
        ] {
            assert_eq!(configured[OsStr::new(key)], Some(OsStr::new(value)));
        }

    }
}

#[test]
fn installed_launch_requires_a_registry_match_and_accepts_no_commands() {
    let mut desktop = Desktop::default();
    let id = "xdg-0123456789abcdef0123456789abcdef";

    assert!(Launch::parse(id).unwrap().installed());
    assert!(desktop.command(0, "launch", -1, id).unwrap_err().contains("unavailable"));

    let web = json!({"kind":id, "url":"https://example.org/"}).to_string();

    assert!(desktop.command(0, "launch", -1, &web).unwrap_err().contains("unavailable"));

    for bad in [
        id.to_uppercase(),
        format!("{}g", &id[..35]),
        format!("{id}/../etc"),
        format!("{id} --help"),
        json!({"kind":id, "args":["--help"]}).to_string(),
        json!({"kind":id, "binary":"/bin/sh"}).to_string(),
        json!({"kind":id, "cwd":"/tmp"}).to_string(),
        json!({"kind":id, "url":"file:///tmp/sample"}).to_string(),
    ] {
        assert!(Launch::parse(&bad).is_err(), "{bad}");
    }
}

#[test]
#[ignore = "Requires NOOKEN_COMPOSITOR_LIBRARY with Xwayland, Chrome, GTK 3 and dbus-run-session"]
fn chrome_and_installed_windows() {
    // Keep the process environment private even when the rest of the test
    // binary runs in parallel. The parent also owns all disposable profiles.
    if std::env::var_os("NOOKEN_LAUNCH_LOOPBACK").is_none() {

        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let apps = root.join("data/applications");

        fs::create_dir_all(&apps).unwrap();
        fs::write(
            root.join("page.html"),
            r#"<style>
html { background: rgb(162,75,25) }
@media (max-width: 1100px) { html { background: rgb(50,120,148) } }
</style>
<script>
const theme = matchMedia("(prefers-color-scheme: dark)");
function update() { document.title = "Private browser QA " + (theme.matches ? "dark" : "light"); }
theme.addEventListener("change", update);
update();
</script>"#,
        )
        .unwrap();

        let gtk = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../tests/linux/compositor/test_wayland.py");

        fs::write(
            root.join("open.py"),
            format!(
                r#"import os, subprocess
assert os.getcwd() == os.environ["NOOKEN_WORKSPACE_QA"]
assert os.environ["DBUS_SESSION_BUS_ADDRESS"].startswith("unix:")
subprocess.Popen(["/usr/bin/python3", "-I", "-B", {:?}, "--client"])
"#,
                gtk
            ),
        )
        .unwrap();

        for (backend, prefix) in [("GTK", ""), ("X11", "/usr/bin/env GDK_BACKEND=x11 ")] {

            let entry = format!(
                "[Desktop Entry]\nName=QA {backend}\nType=Application\nExec={prefix}/usr/bin/python3 -I -B open.py\nPath={}\n",
                root.display()
            );

            fs::write(apps.join(format!("puffin-{backend}.desktop")), entry).unwrap();

        }

        let status = Command::new(std::env::current_exe().unwrap())
            .args([
                "--ignored",
                "--exact",
                "desktop::launch_tests::chrome_and_installed_windows",
                "--nocapture",
            ])
            .env("NOOKEN_LAUNCH_LOOPBACK", "1")
            .env("NOOKEN_WORKSPACE_QA", root)
            .env("HOME", root)
            .env("XDG_DATA_HOME", root.join("data"))
            .env("XDG_CONFIG_HOME", root.join("config"))
            .env("XDG_CACHE_HOME", root.join("cache"))
            .env("XDG_RUNTIME_DIR", root)
            .env("DBUS_SESSION_BUS_ADDRESS", "disabled:")
            .status()
            .unwrap();

        assert!(status.success());

        return;

    }

    let mut desktop = Desktop::default();
    let mut picker = desktop.command(0, "catalog", -1, "").unwrap();
    let start = Instant::now();

    while picker["pending"] == true {

        assert!(start.elapsed() < Duration::from_secs(10));

        thread::sleep(Duration::from_millis(5));
        picker = desktop.command(0, "catalog_poll", -1, "").unwrap();

    }

    assert!(picker["error"].is_null(), "{picker}");

    let app = |name: &str| {
        picker["apps"].as_array().unwrap().iter().find(|item| item["name"] == name).unwrap()["kind"]
            .as_str()
            .unwrap()
    };

    let cases = [
        ("chrome", "Private browser QA"),
        (r#"{"kind":"chrome","computer":"test"}"#, "Private browser QA"),
        (r#"{"kind":"chrome","computer":"test","instance":1}"#, "Private browser QA"),
        (app("QA GTK"), "Ready"),
        (app("QA X11"), "Ready"),
    ];

    desktop.set_app_theme("dark").unwrap();

    for (slot, (kind, _)) in cases.iter().enumerate() {

        let result = desktop.command(0, "launch", -1, kind).unwrap();

        assert_eq!(result["started"], true);

        desktop.command(0, "bind", slot as i64, result["token"].as_str().unwrap()).unwrap();

    }

    let wait = |desktop: &mut Desktop, theme: Option<&str>| {

        let start = Instant::now();

        loop {

            let mut ready = true;

            for (slot, (_, title)) in cases.iter().enumerate() {

                let client = desktop.client(slot as i64).unwrap();

                client.update();

                let info = client.info("fixture");

                assert!(start.elapsed() < Duration::from_secs(20), "{info}");
                assert!(client.error.is_none(), "{info}");

                ready &= if let Some(mode) = theme {

                    let actual = info["title"].as_str().unwrap();

                    !client.closed && client.frames > 0 && actual.contains(title) && (client.launch.installed() || actual.contains(mode))

                } else {
                    client.closed
                };

            }

            if ready {
                return;
            }

            thread::sleep(Duration::from_millis(4));

        }

    };

    wait(&mut desktop, Some("dark"));

    // A static page must publish its new pixels after a resize, even without
    // animation or input to trigger another repaint.
    for (width, height, mut expected) in [(977, 691, [50, 120, 148, 255]), (1220, 790, [162, 75, 25, 255])] {

        desktop.command(0, "resize", 0, &format!("{width}x{height}")).unwrap();

        if desktop.client(0).unwrap().api.bgra {
            expected.swap(0, 2);
        }

        let centre = ((width * (height / 2) + width / 2) * 4) as usize;
        let start = Instant::now();

        while !desktop
            .changed(0)
            .is_some_and(|frame| (frame.width, frame.height) == (width, height) && frame.pixels[centre..centre + 4] == expected)
        {

            assert!(start.elapsed() < Duration::from_secs(5), "Missing pixels at {width}x{height}");

            thread::sleep(Duration::from_millis(4));

        }

    }

    // Both short-lived .desktop launchers have left their windows running.
    // Their private settings sessions must survive with all three browsers.
    for name in ["light", "dark", "system"] {

        let result = desktop.set_app_theme(name).unwrap();

        assert_eq!(result["notified"], cases.len());
        assert_eq!(desktop.set_app_theme(name).unwrap()["notified"], 0);

        wait(&mut desktop, Some(if name == "dark" { "dark" } else { "light" }));

    }

    let chrome = desktop.command(0, "launch", -1, "chrome").unwrap();

    assert_eq!(chrome["started"], false);
    assert_eq!(chrome["token"], desktop.slots[&0]);

    for slot in 0..cases.len() {
        desktop.command(0, "close", slot as i64, "").unwrap();
    }

    wait(&mut desktop, None);
}

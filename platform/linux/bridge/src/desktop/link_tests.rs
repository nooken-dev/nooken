//! Real apps on private displays open links in each other's schemes. The test
//! stands in for the game, which starts apps and shows the requested windows.
use super::*;
use std::{fs, process::Child, thread};

const TIMEOUT: Duration = Duration::from_secs(20);
const FIXTURE: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../tests/game/fixtures/link_app.py");

struct Session {
    desktop: Desktop,
    root: PathBuf,
    app: String,
    sender: String,
    several: String,
    open: Vec<String>,
}

/// Run a test again in a process with a disposable home and session.
fn private(name: &str) -> Option<Session> {
    if let Some(root) = std::env::var_os("PUFFIN_LINK_TEST") {
        return Some(Session::new(PathBuf::from(root)));
    }

    let temp = tempfile::Builder::new().prefix("pl").tempdir().unwrap();
    let root = temp.path();
    let status = Command::new(std::env::current_exe().unwrap())
        .args(["--ignored", "--exact", "--nocapture", &format!("desktop::link_tests::{name}")])
        .env("PUFFIN_LINK_TEST", root)
        .env("HOME", root)
        .env("XDG_DATA_HOME", root.join("data"))
        .env("XDG_CONFIG_HOME", root.join("config"))
        .env("XDG_CACHE_HOME", root.join("cache"))
        .env("XDG_STATE_HOME", root.join("state"))
        .env("XDG_RUNTIME_DIR", root)
        .env("DBUS_SESSION_BUS_ADDRESS", "disabled:")
        .env("PUFFIN_T3_EVENTS", "0")
        .env_remove("PUFFIN_WORKSPACE_QA")
        .status()
        .unwrap();

    assert!(status.success());

    None
}

impl Session {
    fn new(root: PathBuf) -> Self {
        let apps = root.join("data/applications");
        let log = root.join("log");
        let unlisted = root.join("unlisted.py");
        let program = format!("/usr/bin/python3 {FIXTURE} {}", log.display());

        fs::create_dir_all(&apps).unwrap();
        fs::write(&log, "").unwrap();
        fs::write(root.join("notes.test"), "test").unwrap();
        fs::copy(FIXTURE, &unlisted).unwrap();

        for (id, keys) in [
            (
                "link-app",
                format!("Name=Link app\nExec={program} %u\nMimeType=x-scheme-handler/puffin-test;"),
            ),
            // As VS Code does, use a second, hidden entry with another option.
            (
                "link-app-url",
                format!("Name=Links\nExec={program} --open-url %U\nNoDisplay=true\nMimeType=x-scheme-handler/puffin-hidden;"),
            ),
            ("sender", format!("Name=Sender\nExec={program} --name=Sender")),
            (
                "several",
                format!("Name=Several\nExec={program} --name=Several --several %u\nMimeType=x-scheme-handler/puffin-several;"),
            ),
            (
                "unlisted",
                format!(
                    "Name=Unlisted\nExec=/usr/bin/python3 {} {} --name=Unlisted %u\nNoDisplay=true\n\
                     MimeType=x-scheme-handler/puffin-unlisted;",
                    unlisted.display(),
                    log.display()
                ),
            ),
            (
                "reader",
                format!("Name=Reader\nExec={program} --name=Reader %f\nMimeType=text/x-test;"),
            ),
            (
                "com.t3tools.T3Code",
                format!("Name=T3 Code\nExec={program} --name=T3 %U\nNoDisplay=true\nMimeType=x-scheme-handler/t3code;"),
            ),
        ] {
            fs::write(
                apps.join(format!("{id}.desktop")),
                format!("[Desktop Entry]\nType=Application\n{keys}\n"),
            )
            .unwrap();
        }

        fs::create_dir_all(root.join("config")).unwrap();
        fs::write(
            root.join("config/mimeapps.list"),
            "[Default Applications]\nx-scheme-handler/puffin-test=link-app.desktop\n\
             x-scheme-handler/puffin-hidden=link-app-url.desktop\nx-scheme-handler/puffin-unlisted=unlisted.desktop\n\
             x-scheme-handler/puffin-several=several.desktop\n\
             x-scheme-handler/t3code=com.t3tools.T3Code.desktop\ntext/x-test=reader.desktop\n",
        )
        .unwrap();
        fs::create_dir_all(root.join("data/mime/packages")).unwrap();
        fs::write(
            root.join("data/mime/packages/test.xml"),
            r#"<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
<mime-type type="text/x-test"><glob pattern="*.test"/></mime-type></mime-info>"#,
        )
        .unwrap();

        assert!(
            Command::new("update-mime-database")
                .arg(root.join("data/mime"))
                .status()
                .unwrap()
                .success()
        );

        // Stand in for the T3 that Puffin Bay installs.
        let bin = root.join(".local/bin");
        let launcher = bin.join("puffin-t3");

        fs::create_dir_all(&bin).unwrap();
        fs::write(&launcher, format!("#!/bin/sh\nexec {program} --name=T3 \"$@\"\n")).unwrap();
        fs::set_permissions(&launcher, std::os::unix::fs::PermissionsExt::from_mode(0o700)).unwrap();

        let mut desktop = Desktop::default();
        let start = Instant::now();
        let mut catalog = desktop.command(0, "catalog", -1, "").unwrap();

        while catalog["pending"] == true {

            assert!(start.elapsed() < TIMEOUT);

            thread::sleep(Duration::from_millis(5));
            catalog = desktop.command(0, "catalog_poll", -1, "").unwrap();

        }

        let kind = |name: &str| {

            let apps = catalog["apps"].as_array().unwrap();
            let app = apps.iter().find(|app| app["name"] == name).expect(name);

            app["kind"].as_str().unwrap().to_owned()

        };

        Self {
            app: kind("Link app"),
            sender: kind("Sender"),
            several: kind("Several"),
            desktop,
            root,
            open: Vec::new(),
        }
    }

    /// Everything the apps have recorded so far.
    fn log(&self, event: &str) -> Vec<Value> {
        fs::read_to_string(self.root.join("log"))
            .unwrap()
            .lines()
            .map(|line| serde_json::from_str::<Value>(line).unwrap())
            .filter(|line| line["event"] == event)
            .collect()
    }

    /// Service the windows once, as the game does for each frame.
    fn frame(&mut self) -> Option<Value> {
        for slot in 0..self.open.len() {
            if let Some(client) = self.desktop.client(slot as i64) {
                client.update();
            }
        }

        let mut reply = self.desktop.command(0, "pump", 0, "[]").unwrap();

        thread::sleep(Duration::from_millis(4));
        reply.get_mut("app_open").map(Value::take)
    }

    fn launch(&mut self, request: &Value) -> Value {
        let reply = self.desktop.command(0, "launch", -1, &request.to_string()).unwrap();
        let slot = self.open.len() as i64;
        let token = reply["token"].as_str().unwrap().to_owned();

        assert_eq!(reply["started"], true);

        self.desktop.command(0, "bind", slot, &token).unwrap();
        self.open.push(token);
        reply
    }

    /// Start an app and return the folder that this copy uses.
    fn start(&mut self, request: &Value) -> PathBuf {
        let copies = self.log("start").len();
        let slot = self.open.len() as i64;
        let start = Instant::now();

        self.launch(request);

        while self.log("start").len() == copies || !self.desktop.client(slot).is_some_and(|client| client.frames > 0) {

            assert!(start.elapsed() < TIMEOUT, "The app did not open.");

            self.frame();

        }

        PathBuf::from(self.log("start")[copies]["folder"].as_str().unwrap())
    }

    fn focus(&mut self, slot: usize) {
        self.desktop.command(0, "focus", slot as i64, "").unwrap();
    }

    /// Have an app open an address, then wait for the game to be told.
    fn open(&mut self, from: &Path, address: &str) {
        fs::write(from.join("next"), address).unwrap();
        fs::rename(from.join("next"), from.join("open")).unwrap();
    }

    fn event(&mut self) -> Value {
        let start = Instant::now();

        loop {

            if let Some(event) = self.frame() {
                return event;
            }

            assert!(start.elapsed() < TIMEOUT, "No request reached the game.");

        }
    }

    /// Open a link and return the folder of the copy that received it.
    fn send(&mut self, from: &Path, address: &str) -> (PathBuf, Option<Value>) {
        let link = address.trim_start_matches("glib ").trim_start_matches("file://");
        let received = self.log("link").len();
        let start = Instant::now();
        let mut event = None;

        self.open(from, address);

        while self.log("link").len() == received {

            assert!(start.elapsed() < TIMEOUT, "No app received the link.");

            event = event.or(self.frame());

        }

        let entry = self.log("link").pop().unwrap();

        assert_eq!(entry["link"], link);

        (PathBuf::from(entry["folder"].as_str().unwrap()), event)
    }

    /// Open a link as the game would, and make sure no outside copy sees it.
    fn stays_inside(&mut self, from: &Path, link: &str) {
        let regular = self.root.join("config");
        let start = Instant::now();

        self.open(from, link);

        while start.elapsed() < Duration::from_secs(3) {
            if let Some(event) = self.frame()
                && event.get("link").is_some()
            {
                self.launch(&json!({"kind":event["kind"], "link":event["link"], "shared":true}));
            }
        }

        let received = self.log("link");

        assert!(
            received.iter().all(|entry| entry["config"] != regular.to_str().unwrap()),
            "{link}: {received:?}"
        );
    }

    /// Start an app outside the game, with the user's regular profile.
    fn host_copy(&self, name: &str) -> Host {
        let copies = self.log("start").len();
        let child = Command::new("/usr/bin/python3")
            .arg(FIXTURE)
            .arg(self.root.join("log"))
            .args(["--host", name])
            .spawn()
            .unwrap();

        while self.log("start").len() == copies {
            thread::sleep(Duration::from_millis(5));
        }

        Host(child)
    }
}

struct Host(Child);

impl Drop for Host {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn t3(instance: u64) -> Value {
    json!({"kind":"t3", "instance":instance, "shared":instance == 0})
}

#[test]
#[ignore = "Requires PUFFIN_COMPOSITOR_LIBRARY, GTK 3 and dbus-daemon"]
fn a_link_reaches_the_copy_already_open() {
    let Some(mut session) = private("a_link_reaches_the_copy_already_open") else {
        return;
    };

    let (app, sender) = (json!({"kind":session.app}), json!({"kind":session.sender}));
    let app = session.start(&app);
    let t3 = session.start(&t3(0));
    let sender = session.start(&sender);
    let copies = session.log("start").len();

    for (from, link, expected, slot) in [
        (&sender, "puffin-test://signed-in/?code=one&next=$HOME", &app, 0),
        (&sender, "t3code://signed-in/?code=two", &t3, 1),
        // Every character has to survive, even where GIO would add a slash.
        (&sender, "puffin-hidden://signed-in?code=three", &app, 0),
        // The sender's own profile knows no handler, so GLib asks the portal.
        (&sender, "glib puffin-test://signed-in/?code=four", &app, 0),
        // With the regular profile, GLib starts the handler by itself.
        (&t3, "glib puffin-test://signed-in/?code=five", &app, 0),
    ] {

        let (received, event) = session.send(from, link);

        assert_eq!(&received, expected, "{link}");

        // The game only learns which window to show.
        let event = event.expect("a window to show");

        assert_eq!(event["token"], session.open[slot]);

        assert!(!event.to_string().contains("signed-in"));

    }

    assert_eq!(session.log("start").len(), copies, "A second copy was started.");
}

#[test]
#[ignore = "Requires PUFFIN_COMPOSITOR_LIBRARY, GTK 3 and dbus-daemon"]
fn an_app_can_open_another_window_for_a_link() {
    let Some(mut session) = private("an_app_can_open_another_window_for_a_link") else {
        return;
    };

    let several = json!({"kind":session.several});
    let sender = json!({"kind":session.sender});
    let several = session.start(&several);
    let sender = session.start(&sender);

    assert_eq!(session.send(&sender, "puffin-several://second/window").0, several);

    // The new process belongs to the open app, whose portal still serves it.
    assert_eq!(session.event()["link"], "puffin-test://from/portal");

    let displays: Vec<_> = session.log("start").iter().map(|entry| entry["display"].clone()).collect();

    assert_eq!(displays.len(), 3);
    assert_eq!(displays[0], displays[2]);
}

#[test]
#[ignore = "Requires PUFFIN_COMPOSITOR_LIBRARY, GTK 3 and dbus-daemon"]
fn a_link_returns_to_the_copy_that_opened_the_browser() {
    let Some(mut session) = private("a_link_returns_to_the_copy_that_opened_the_browser") else {
        return;
    };

    let (app, sender) = (session.app.clone(), json!({"kind":session.sender}));
    let copies = [
        session.start(&t3(0)),
        session.start(&t3(1)),
        session.start(&json!({"kind":app})),
        session.start(&json!({"kind":app, "instance":1})),
    ];
    let sender = session.start(&sender);

    for (scheme, first) in [("t3code", 0), ("puffin-test", 2)] {

        // Without a web page to return from, the last window used gets it.
        for slot in [first, first + 1, first] {

            session.focus(slot);
            session.focus(4);

            assert_eq!(session.send(&sender, &format!("{scheme}://used/last")).0, copies[slot]);

        }

        for (signing_in, other) in [(first + 1, first), (first, first + 1)] {

            session.focus(signing_in);
            session.open(&copies[signing_in].clone(), "https://example.org/sign-in");

            assert_eq!(session.event()["url"], "https://example.org/sign-in");

            session.focus(other);

            assert_eq!(session.send(&sender, &format!("{scheme}://signed/in")).0, copies[signing_in]);

        }

    }
}

#[test]
#[ignore = "Requires PUFFIN_COMPOSITOR_LIBRARY, GTK 3 and dbus-daemon"]
fn a_link_starts_its_app_with_the_usual_profile() {
    let Some(mut session) = private("a_link_starts_its_app_with_the_usual_profile") else {
        return;
    };

    let (app, sender) = (session.app.clone(), json!({"kind":session.sender}));
    let sender = session.start(&sender);

    for (link, kind, profile) in [
        ("puffin-test://welcome", app.as_str(), format!("{app}-0/config/link-app")),
        ("puffin-hidden://welcome", app.as_str(), format!("{app}-0/config/link-app")),
        ("t3code://welcome", "t3", session.root.join("config/t3").display().to_string()),
        // Nothing in the app picker starts this one.
        ("puffin-unlisted://welcome", "default_app", "default-apps/config/unlisted".into()),
    ] {

        // The bridge must not reuse a copy from an earlier round.
        for slot in 1..session.open.len() {
            let _ = session.desktop.command(0, "close", slot as i64, "");
        }

        let start = Instant::now();

        while (1..session.open.len()).any(|slot| !session.desktop.client(slot as i64).is_none_or(|client| client.closed)) {

            assert!(start.elapsed() < TIMEOUT);

            session.frame();

        }

        session.open(&sender, link);

        let event = session.event();

        assert_eq!(event["kind"], kind, "{link}");
        assert_eq!(event["link"], link);

        let folder = session.start(&json!({"kind":kind, "link":link, "shared":true}));
        let start = Instant::now();

        assert!(folder.to_str().unwrap().ends_with(&profile), "{}", folder.display());

        while session.log("link").last().is_none_or(|entry| entry["link"] != link) {

            assert!(start.elapsed() < TIMEOUT, "The link did not follow the new window.");

            session.frame();

        }

        assert_eq!(session.log("link").last().unwrap()["folder"], folder.to_str().unwrap());

    }

    assert_eq!(session.log("link").len(), 4);
}

#[test]
#[ignore = "Requires PUFFIN_COMPOSITOR_LIBRARY, GTK 3 and dbus-daemon"]
fn a_copy_outside_the_game_never_gets_a_link() {
    let Some(mut session) = private("a_copy_outside_the_game_never_gets_a_link") else {
        return;
    };

    let host = session.host_copy("--name=T3");
    let sender = json!({"kind":session.sender});
    let sender = session.start(&sender);

    // T3 shares its regular profile with this copy, which takes over the
    // launch. The link must not go with it.
    session.stays_inside(&sender, "t3code://private");
    drop(host);

    let _host = session.host_copy("--name=Link app");
    let t3 = session.start(&t3(0));

    session.stays_inside(&sender, "puffin-test://private/one");
    session.stays_inside(&t3, "glib puffin-test://private/two");
}

#[test]
#[ignore = "Requires PUFFIN_COMPOSITOR_LIBRARY, GTK 3 and dbus-daemon"]
fn web_links_and_files_keep_their_routes() {
    let Some(mut session) = private("web_links_and_files_keep_their_routes") else {
        return;
    };

    let sender = json!({"kind":session.sender});
    let sender = session.start(&sender);

    for link in ["https://example.org/a?b=$HOME", "http://localhost:8080/"] {

        session.open(&sender, link);

        let event = session.event();

        assert_eq!(event, json!({"url":link, "computer":"", "background":true}));

    }

    // A document handler still runs beside the app that asked, never with a
    // profile that another window could share. GLib keeps starting it itself.
    let t3 = session.start(&t3(0));
    let file = format!("file://{}", session.root.join("notes.test").display());

    for (from, address, profile) in [
        (&sender, file.clone(), "default-apps/config/reader"),
        (&t3, format!("glib {file}"), "config/reader"),
    ] {

        let (folder, event) = session.send(from, &address);

        assert_eq!(event, None);

        assert!(folder.ends_with(profile), "{}", folder.display());

    }

    assert!(session.root.join("config/reader").is_dir());
}

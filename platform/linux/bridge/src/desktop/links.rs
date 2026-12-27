//! Route hosted app requests and install the session's file and link openers.
use super::session;
use serde::Deserialize;
use serde_json::{Value, json};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixDatagram;
use std::path::Path;
use std::process::Command;

// A sign-in link can carry a whole token, and names its handler as well.
const LIMIT: usize = 32 * 1024 + 5;

/// A link in an app's own scheme and the desktop entry that handles it. This
/// comes from a hosted app. It can only pick from the apps in our registry,
/// whose commands and profiles we supply. Keep the link out of logs and errors.
#[derive(Deserialize)]
pub(super) struct AppLink {
    pub(super) link: String,
    pub(super) id: String,
    pub(super) runs: Vec<String>,
}

pub(super) enum Request {
    /// A web page or file, as an event for the game.
    Item(Value),
    App(AppLink),
}

pub(super) struct Inbox {
    socket: UnixDatagram,
    _directory: tempfile::TempDir,
}

impl Inbox {
    pub(super) fn install(command: &mut Command, display: &Path) -> std::io::Result<Self> {
        let directory = tempfile::Builder::new()
            .prefix("links-")
            .tempdir_in(display.parent().ok_or(std::io::ErrorKind::InvalidInput)?)?;
        let address = directory.path().join("open");
        let socket = UnixDatagram::bind(&address)?;

        socket.set_nonblocking(true)?;

        let launcher = directory.path().join("xdg-open");

        fs::write(&launcher, include_str!("../../scripts/desktop/xdg_open.py"))?;
        fs::set_permissions(&launcher, fs::Permissions::from_mode(0o700))?;
        fs::write(directory.path().join("puffin-open.py"), super::catalog::SCRIPT)?;

        for name in ["gio", "gio-launch-desktop"] {
            std::os::unix::fs::symlink("xdg-open", directory.path().join(name))?;
        }

        for (key, saved) in [
            ("XDG_CONFIG_HOME", "NOOKEN_ASSOCIATIONS_XDG_CONFIG_HOME"),
            ("XDG_DATA_HOME", "NOOKEN_ASSOCIATIONS_XDG_DATA_HOME"),
        ] {
            command.env(saved, std::env::var_os(key).unwrap_or_default());
        }

        let path = std::env::var_os("PATH").unwrap_or_else(|| "/usr/bin:/bin".into());
        let search = std::env::join_paths(std::iter::once(directory.path().to_path_buf()).chain(std::env::split_paths(&path)))
            .map_err(std::io::Error::other)?;

        command
            .env("PATH", search)
            .env("BROWSER", &launcher)
            .env("GIO_LAUNCH_DESKTOP", directory.path().join("gio-launch-desktop"))
            .env("CHROME_USER_DATA_DIR", directory.path().join("chrome"))
            .env("NOOKEN_APP_LAUNCH_DIR", directory.path())
            .env("NOOKEN_WEB_LINK_SOCKET", &address);

        Ok(Self {
            socket,
            _directory: directory,
        })
    }

    pub(super) fn next(&self) -> Option<Request> {
        let mut buffer = [0; LIMIT + 1];
        let size = self.socket.recv(&mut buffer).ok()?;
        let target = std::str::from_utf8(&buffer[..size]).ok()?;
        let local_file = |path: &str| size <= 8192 && path.starts_with('/') && !path.contains('\0');

        if let Some(request) = target.strip_prefix("link\0") {

            let request: AppLink = (size <= LIMIT).then(|| serde_json::from_str(request).ok())??;

            return session::app_link(&request.link).then_some(Request::App(request));

        }

        if let Some(path) = target.strip_prefix("chrome\0") {
            return local_file(path).then(|| Request::Item(json!({"chrome_file":path})));
        }

        if local_file(target) {
            return Some(Request::Item(json!({"path":target})));
        }

        if size <= 256 && target.starts_with("nooken://install/") {
            return Some(Request::Item(json!({"plugin_install":target})));
        }

        session::web_link(target).then(|| Request::Item(json!({"url":target})))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_plain_app_links_with_a_handler_are_accepted() {
        let runtime = tempfile::tempdir().unwrap();
        let mut app = Command::new("app");
        let inbox = Inbox::install(&mut app, &runtime.path().join("wayland")).unwrap();
        let address = app
            .get_envs()
            .find(|(key, _)| *key == "NOOKEN_WEB_LINK_SOCKET")
            .unwrap()
            .1
            .unwrap()
            .to_owned();
        let sender = UnixDatagram::unbound().unwrap();

        let send = |message: &str| {

            sender.send_to(message.as_bytes(), &address).unwrap();
            inbox.next()

        };

        let Some(Request::Item(item)) = send("nooken://install/office") else {
            panic!("missing install request");
        };

        assert_eq!(item, json!({"plugin_install":"nooken://install/office"}));

        assert!(send("nooken://shell/office").is_none());

        let request = |link: &str| {
            format!(
                "link\0{}",
                json!({"link":link, "id":"app.desktop", "runs":["/usr/bin/app", "--url"]})
            )
        };

        for link in [
            "t3code://signed-in?code=$HOME&next=%2F",
            "tg:resolve",
            "web+app://a b",
            &format!("app:{}", "x".repeat(20_000)),
        ] {

            let Some(Request::App(app)) = send(&request(link)) else {
                panic!("{link}");
            };

            assert_eq!(app.link, link);
            assert_eq!(app.id, "app.desktop");
            assert_eq!(app.runs, ["/usr/bin/app", "--url"]);

        }

        for link in [
            "",
            "/tmp/file",
            "--option",
            "-x:y",
            "no scheme:x",
            "1app://x",
            "file:///etc/passwd",
            "HTTPS://example.org/",
            "app://a\nb",
            "app://a\0b",
            &format!("app:{}", "x".repeat(LIMIT)),
        ] {
            assert!(send(&request(link)).is_none(), "{link:.40}");
        }

        for message in ["link\0", "link\0{}", "link\0app://x", "app://x"] {
            assert!(send(message).is_none(), "{message}");
        }

        assert!(matches!(send("https://example.org/"), Some(Request::Item(event)) if event["url"] == "https://example.org/"));
    }
}

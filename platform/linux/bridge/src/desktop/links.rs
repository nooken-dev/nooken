//! Route hosted app requests and install the session's file and link openers.
use serde_json::{Value, json};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixDatagram;
use std::path::Path;
use std::process::Command;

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
        std::os::unix::fs::symlink("xdg-open", directory.path().join("gio"))?;

        for (key, saved) in [
            ("XDG_CONFIG_HOME", "PUFFIN_ASSOCIATIONS_XDG_CONFIG_HOME"),
            ("XDG_DATA_HOME", "PUFFIN_ASSOCIATIONS_XDG_DATA_HOME"),
        ] {
            command.env(saved, std::env::var_os(key).unwrap_or_default());
        }

        let path = std::env::var_os("PATH").unwrap_or_else(|| "/usr/bin:/bin".into());
        let search = std::env::join_paths(std::iter::once(directory.path().to_path_buf()).chain(std::env::split_paths(&path)))
            .map_err(std::io::Error::other)?;

        command
            .env("PATH", search)
            .env("BROWSER", &launcher)
            .env("CHROME_USER_DATA_DIR", directory.path().join("chrome"))
            .env("PUFFIN_APP_LAUNCH_DIR", directory.path())
            .env("PUFFIN_WEB_LINK_SOCKET", &address);

        Ok(Self {
            socket,
            _directory: directory,
        })
    }

    pub(super) fn next(&self) -> Option<Value> {
        let mut buffer = [0; 8193];
        let size = self.socket.recv(&mut buffer).ok()?;
        let target = std::str::from_utf8(&buffer[..size]).ok()?;
        let local_file = |path: &str| size <= 8192 && path.starts_with('/') && !path.contains('\0');

        if let Some(path) = target.strip_prefix("chrome\0") {
            return local_file(path).then(|| json!({"chrome_file":path}));
        }

        if local_file(target) {
            return Some(json!({"path":target}));
        }

        super::session::web_link(target).then(|| json!({"url":target}))
    }
}

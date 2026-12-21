//! Serve web links from hosted apps on the game's own desktop.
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
        let path = std::env::var_os("PATH").unwrap_or_else(|| "/usr/bin:/bin".into());
        let search = std::env::join_paths(
            std::iter::once(directory.path().to_path_buf()).chain(std::env::split_paths(&path)),
        )
        .map_err(std::io::Error::other)?;
        command
            .env("PATH", search)
            .env("BROWSER", &launcher)
            .env("PUFFIN_WEB_LINK_SOCKET", &address);
        Ok(Self {
            socket,
            _directory: directory,
        })
    }

    pub(super) fn next(&self) -> Option<String> {
        let mut buffer = [0; 8193];
        let size = self.socket.recv(&mut buffer).ok()?;
        let url = std::str::from_utf8(&buffer[..size]).ok()?;
        super::session::web_link(url).then(|| url.to_owned())
    }
}

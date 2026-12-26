//! Desktop IDs are opaque. Keep executable paths, arguments and working
//! directories on the Linux side, including when using the Windows presenter.
use super::catalog::{self, Catalog, Entry};
use rustix::fs::{Access, AtFlags, CWD, accessat};
use serde_json::{Value, json};

use std::{
    path::Path,
    process::Command,
    thread::{self, JoinHandle},
};

pub(super) fn installed_id(kind: &str) -> bool {
    kind.strip_prefix("xdg-")
        .is_some_and(|id| id.len() == 32 && id.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)))
}

type Scan = Result<Catalog, String>;

#[derive(Default)]
pub(super) struct Registry {
    catalog: Catalog,
    revision: u64,
    scanning: Option<JoinHandle<Scan>>,
    error: Option<String>,
}

impl Drop for Registry {
    fn drop(&mut self) {
        // Finish the bounded scanner before Godot unloads the extension.
        if let Some(scan) = self.scanning.take() {
            let _ = scan.join();
        }
    }
}

impl Registry {
    /// One scan per picker open. Polling never starts a worker or retransmits
    /// icons while a scan is running. Reopening can use the previous results.
    pub(super) fn query(&mut self, refresh: bool, known: &str) -> Value {
        if let Some(scan) = self.scanning.take_if(|scan| scan.is_finished()) {
            match scan.join() {
                Ok(Ok(catalog)) => {

                    if self.catalog != catalog {

                        self.revision += 1;
                        self.catalog = catalog;

                    }

                    self.error = None;

                }

                Ok(Err(error)) => self.error = Some(error),
                Err(_) => self.error = Some("Could not read installed apps.".into()),
            }
        }

        if refresh && self.scanning.is_none() {

            self.error = None;

            match thread::Builder::new().name("Installed apps".into()).spawn(catalog::scan) {
                Ok(scan) => self.scanning = Some(scan),
                Err(_) => self.error = Some("Could not start the installed apps scan.".into()),
            }

        }

        let pending = self.scanning.is_some();
        let mut response = json!({"pending": pending, "revision": self.revision});

        // The UI already has this revision, including its decoded icon cache.
        if (refresh || !pending) && known.parse::<u64>().ok() != Some(self.revision) {

            response["apps"] = Value::Array(
                self.catalog
                    .apps
                    .iter()
                    .map(|entry| {

                        let mut row = json!({"kind":entry.kind, "name":entry.name, "terms":entry.terms, "icon":entry.icon});

                        if !entry.window_ids.is_empty() {
                            row["window_ids"] = json!(entry.window_ids);
                        }

                        if entry.file_manager {
                            row["file_manager"] = Value::Bool(true);
                        }

                        if entry.browser {
                            row["browser"] = Value::Bool(true);
                        }

                        row

                    })
                    .collect(),
            );

            response["stock"] = json!(self.catalog.stock);
            response["default_browser"] = json!(self.catalog.default_browser);

            if !self.catalog.icons.is_empty() {
                response["icons"] = json!(self.catalog.icons);
            }

        }

        if let Some(error) = &self.error {
            response["error"] = json!(error);
        }

        response
    }

    #[cfg(feature = "godot")]
    pub(super) fn handlers(&self, id: &str, runs: &[String]) -> [Vec<String>; 2] {
        self.catalog.handlers(id, runs)
    }

    pub(super) fn terminal(&self, launch: &super::Launch) -> Option<super::terminal::Terminal> {
        let home = dirs::home_dir()?;

        super::terminal::resolve(
            &home,
            &launch.kind,
            launch.terminal_command(),
            self.catalog.terminal.as_ref(),
            &self.catalog.terminals,
        )
    }

    pub(super) fn lookup(&self, kind: &str) -> Result<&Entry, String> {
        // A launcher or its package can be removed while the picker is open.
        self.catalog
            .apps
            .iter()
            .find(|e| e.kind == kind)
            .filter(|e| {
                e.source.is_absolute()
                    && e.current()
                    && e.binary.is_absolute()
                    && e.binary.is_file()
                    && accessat(CWD, &e.binary, Access::EXEC_OK, AtFlags::EACCESS).is_ok()
                    && e.cwd.as_deref().is_none_or(|dir| dir.is_absolute() && dir.is_dir())
            })
            .ok_or_else(|| "This app is unavailable. Reopen the app picker to refresh installed apps.".into())
    }
}

pub(super) fn command(entry: &Entry, portal: bool, link: Option<&str>) -> Result<Command, String> {
    // The entry that handles links can differ from the one in the app picker.
    let deliver = link.map(|link| ["-I", "-B", "-c", catalog::SCRIPT, "--deliver", link].map(String::from));

    let (binary, args) = match &deliver {
        Some(args) => (Path::new("/usr/bin/python3"), &args[..]),
        None => (entry.binary.as_path(), &entry.args[..]),
    };

    if portal {

        let mut cmd = super::files::app_command(binary)?;

        cmd.env("PUFFIN_APP_INSTALLED", "1").args(args);
        return Ok(cmd);

    }

    // GApplication and other single-instance clients must register against a
    // private bus. Executable and argv come only from local desktop metadata.
    let mut command = super::files::private_bus(binary)?;

    command.args(args);
    Ok(command)
}

#[cfg(test)]
mod tests {
    use super::*;

    use std::{
        fs,
        os::unix::fs::PermissionsExt,
        sync::mpsc,
        time::{Duration, Instant},
    };

    fn fixture(root: &Path) -> Entry {
        Entry {
            kind: "xdg-0123456789abcdef0123456789abcdef".into(),
            name: "Notebook".into(),
            terms: "open notes".into(),
            window_ids: Vec::new(),
            file_manager: false,
            browser: false,
            icon: "icon".into(),
            source: root.join("launcher.desktop"),
            source_stamp: None,
            binary: root.join("app"),
            args: vec!["$HOME; a single literal argument".into()],
            cwd: Some(root.to_owned()),
            runs: Vec::new(),
        }
    }

    #[test]
    fn pending_polls_skip_icons_and_refresh_replaces_the_registry() {
        let root = tempfile::tempdir().unwrap();
        let (tx, rx) = mpsc::channel();

        let mut registry = Registry {
            catalog: Catalog {
                apps: vec![fixture(root.path())],
                ..Catalog::default()
            },
            revision: 2,
            scanning: Some(thread::spawn(move || rx.recv().unwrap())),
            error: None,
        };

        // Release the worker before asserting so a failure cannot block Drop.
        let cached = registry.query(true, "");
        let known = registry.query(true, "2");
        let polling = registry.query(false, "2");

        tx.send(Ok(Catalog::default())).unwrap();

        assert_eq!(
            cached,
            json!({"pending":true, "revision":2, "stock":[], "default_browser":"", "apps":[{
                "kind":"xdg-0123456789abcdef0123456789abcdef",
                "name":"Notebook", "terms":"open notes", "icon":"icon"
            }]})
        );

        assert_eq!(known, json!({"pending":true, "revision":2}));
        assert_eq!(polling, known);

        let deadline = Instant::now() + Duration::from_secs(2);

        while registry.scanning.as_ref().is_some_and(|scan| !scan.is_finished()) {

            assert!(Instant::now() < deadline);

            thread::yield_now();

        }

        assert_eq!(
            registry.query(false, "2"),
            json!({
                "pending":false, "revision":3, "apps":[], "stock":[], "default_browser":""
            })
        );

        assert_eq!(registry.query(false, "3"), json!({"pending":false, "revision":3}));
    }

    #[test]
    fn stale_desktop_entries_and_non_executables_are_rejected() {
        let root = tempfile::tempdir().unwrap();
        let entry = fixture(root.path());
        let mut registry = Registry::default();

        registry.catalog.apps.push(entry.clone());
        std::os::unix::fs::symlink(&entry.binary, &entry.source).unwrap();
        fs::write(&entry.binary, "test").unwrap();
        fs::set_permissions(&entry.binary, fs::Permissions::from_mode(0o700)).unwrap();

        assert!(registry.lookup(&entry.kind).is_ok());

        fs::remove_file(&entry.source).unwrap();

        assert!(registry.lookup(&entry.kind).is_err());

        std::os::unix::fs::symlink(&entry.binary, &entry.source).unwrap();
        fs::set_permissions(&entry.binary, fs::Permissions::from_mode(0o600)).unwrap();

        assert!(registry.lookup(&entry.kind).is_err());

        fs::remove_file(&entry.binary).unwrap();

        assert!(registry.lookup(&entry.kind).is_err());
    }
}

//! Linux app identity and launch settings. A Wayland socket isolates display
//! traffic, while the profile determines which documents and cookies reopen.
use super::{LIMIT, application};
use std::{
    fs,
    os::unix::fs::DirBuilderExt,
    path::{Path, PathBuf},
    process::Command,
};

/// A computer is the persistent object identity, never a numbered monitor.
/// An empty computer ID with instance zero keeps the original personal profile.
#[derive(Debug, PartialEq, Eq, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Launch {
    pub(super) kind: String,
    #[serde(default)]
    pub(super) computer: String,
    #[serde(default)]
    pub(super) instance: u8,
}

impl Launch {
    pub(super) fn parse(argument: &str) -> Result<Self, String> {
        let request = if argument.trim_start().starts_with('{') {
            serde_json::from_str(argument).map_err(|_| "Invalid Linux app session.")?
        } else {
            Self {
                kind: argument.to_string(),
                computer: String::new(),
                instance: 0,
            }
        };
        application(&request.kind)?;
        if usize::from(request.instance) >= LIMIT {
            return Err("Choose a valid app instance.".into());
        }
        Ok(request)
    }

    fn reuse(&self, other: &Self) -> bool {
        matches!(self.kind.as_str(), "firefox" | "t3") && self == other
    }

    /// Reopen a matching profile or reserve an independent instance number
    /// when a multi-window client (such as Mousepad) is already in use.
    pub(super) fn select<'a>(
        &mut self,
        live: impl Iterator<Item = (&'a str, &'a Self)>,
    ) -> Result<Option<&'a str>, String> {
        let mut taken = [false; LIMIT];
        let mut count = 0;
        for (token, other) in live {
            count += 1;
            if self.reuse(other) {
                return Ok(Some(token));
            }
            if self.kind == other.kind && self.computer == other.computer {
                taken[usize::from(other.instance)] = true;
            }
        }
        if count >= LIMIT {
            return Err("Close a Linux app before opening another.".into());
        }
        if taken[usize::from(self.instance)] {
            self.instance = taken
                .iter()
                .position(|used| !used)
                .ok_or("All app instances are busy.")? as u8;
        }
        Ok(None)
    }

    fn profile(&self, data: &Path) -> Option<PathBuf> {
        if self.computer.is_empty() && self.instance == 0 {
            return None;
        }
        // Object IDs can contain separators, Unicode and arbitrary project names.
        // Only the fixed-length digest and allowlisted app enter the pathname.
        let digest = blake3::hash(self.computer.as_bytes()).to_hex();
        Some(
            data.join("puffin-bay/sessions")
                .join(&digest[..32])
                .join(format!("{}-{}", self.kind, self.instance)),
        )
    }

    pub(super) fn configure(&self, command: &mut Command) -> std::io::Result<()> {
        let qa = std::env::var_os("PUFFIN_WORKSPACE_QA")
            .filter(|p| !p.is_empty())
            .or_else(|| std::env::var_os("PUFFIN_WAYLAND_QA").filter(|p| !p.is_empty()))
            .map(PathBuf::from);
        let data = qa
            .as_ref()
            .map(|p| p.join("data"))
            .or_else(dirs::data_dir)
            .ok_or_else(|| std::io::Error::other("No Linux data directory."))?;
        self.set_profile(command, &data, qa.as_deref())
    }

    fn set_profile(
        &self,
        command: &mut Command,
        data: &Path,
        qa: Option<&Path>,
    ) -> std::io::Result<()> {
        let directory = |path: &Path| {
            fs::DirBuilder::new()
                .mode(0o700)
                .recursive(true)
                .create(path)
        };
        if let Some(base) = qa {
            if !base.is_absolute() {
                return Err(std::io::Error::other("Expected an absolute QA directory."));
            }
            if self.kind == "t3" {
                let home = base.join("t3-home");
                directory(&home)?;
                command
                    .env("HOME", &home)
                    .env("T3CODE_HOME", home.join(".t3"))
                    .current_dir(home);
            }
            if matches!(self.kind.as_str(), "editor" | "calculator") {
                command.env("GSETTINGS_BACKEND", "keyfile");
            }
            if self.kind == "firefox" {
                command.env("PUFFIN_FIREFOX_PROFILE", base.join("firefox"));
            }
            if matches!(self.kind.as_str(), "editor" | "calculator" | "t3") {
                command
                    .env("XDG_CONFIG_HOME", base.join("config"))
                    .env("XDG_DATA_HOME", base.join("data"))
                    .env("XDG_CACHE_HOME", base.join("cache"));
            }
        }
        let Some(profile) = self.profile(data) else {
            return Ok(());
        };
        match self.kind.as_str() {
            "firefox" => {
                let target = profile.join("firefox");
                // The real launcher seeds its own clean profiles. In disposable
                // tests only, load the exact same local homepage fixture.
                if let Some(base) = qa {
                    let fixture = base.join("firefox/user.js");
                    if fixture.is_file() && !target.exists() {
                        directory(&target)?;
                        fs::copy(fixture, target.join("user.js"))?;
                    }
                }
                command.env("PUFFIN_FIREFOX_PROFILE", target);
            }
            "t3" => {
                directory(&profile)?;
                // Electron's single-instance lock uses the XDG config directory.
                // T3's server and project database instead live in T3CODE_HOME.
                // Leave the real HOME and CLI credential stores in place.
                command
                    .env("XDG_CONFIG_HOME", profile.join("config"))
                    .env("XDG_CACHE_HOME", profile.join("cache"))
                    .env("T3CODE_HOME", profile.join("state"));
            }
            "editor" | "calculator" => {
                directory(&profile)?;
                // Mousepad can restore another window's documents via dconf,
                // even with its D-Bus single-instance mode disabled. Galculator
                // also saves its settings in the user config directory.
                command
                    .env("XDG_CONFIG_HOME", profile.join("config"))
                    .env("XDG_DATA_HOME", profile.join("data"))
                    .env("XDG_CACHE_HOME", profile.join("cache"))
                    .env("GSETTINGS_BACKEND", "keyfile");
            }
            _ => {}
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn scoped(kind: &str, computer: &str, instance: u8) -> Launch {
        Launch::parse(&json!({"kind":kind, "computer":computer, "instance":instance}).to_string())
            .unwrap()
    }

    #[test]
    fn personal_launcher_preserves_existing_profiles() {
        let raw = Launch::parse("firefox").unwrap();
        assert_eq!(raw, scoped("firefox", "", 0));
        assert!(raw.profile(Path::new("/example")).is_none());
        assert!(scoped("t3", "", 0).profile(Path::new("/example")).is_none());
        for invalid in [
            r#"{"kind":"firefox","instance":-1}"#,
            r#"{"kind":"firefox","instance":10}"#,
            r#"{"kind":"firefox","computer":1}"#,
            r#"{"kind":"firefox","profile":"/tmp/redirect"}"#,
            r#"{"kind":"../firefox"}"#,
            "firefox --profile /tmp/redirect",
        ] {
            assert!(Launch::parse(invalid).is_err(), "accepted {invalid}");
        }
    }

    #[test]
    fn stable_computer_profiles_do_not_depend_on_monitor_slots() {
        let base = Path::new("/safe");
        let computer = "../island//柜台/../../work/b";
        let firefox = scoped("firefox", computer, 0);
        let root = firefox.profile(base).unwrap();
        assert_eq!(root, scoped("firefox", computer, 0).profile(base).unwrap());
        assert!(root.starts_with(base.join("puffin-bay/sessions")));
        assert!(!root.to_str().unwrap().contains(".."));
        assert!(!root.to_str().unwrap().contains("work"));
        for other in [
            scoped("firefox", "work/b", 0),
            scoped("firefox", computer, 1),
            scoped("firefox", "", 1),
            scoped("t3", computer, 0),
            scoped("editor", computer, 0),
        ] {
            assert_ne!(root, other.profile(base).unwrap());
        }
    }

    #[test]
    fn reuse_only_matching_single_instance_clients() {
        for kind in ["t3", "firefox"] {
            let first = scoped(kind, "a", 0);
            assert!(first.reuse(&first));
            assert!(!first.reuse(&scoped(kind, "a", 1)));
            assert!(!first.reuse(&scoped(kind, "b", 0)));
            assert!(!first.reuse(&scoped("terminal", "a", 0)));
        }
        for kind in ["editor", "terminal", "calculator"] {
            let launch = scoped(kind, "a", 0);
            assert!(!launch.reuse(&launch));
        }
    }

    #[test]
    fn choose_free_editor_slots_and_reuse_a_browser_when_full() {
        let mut edit = scoped("editor", "a", 0);
        let editor0 = scoped("editor", "a", 0);
        let editor2 = scoped("editor", "a", 2);
        let other = scoped("editor", "b", 1);
        let live = [("0", &editor0), ("2", &editor2), ("other", &other)];
        assert_eq!(edit.select(live.into_iter()).unwrap(), None);
        assert_eq!(edit.instance, 1);
        let mut browser = scoped("firefox", "a", 1);
        let existing = scoped("firefox", "a", 1);
        let full = std::iter::repeat_n(("x", &editor0), LIMIT - 1).chain([("browser", &existing)]);
        assert!(edit.select(full.clone()).is_err());
        assert_eq!(browser.select(full).unwrap(), Some("browser"));
    }

    fn env(cmd: &Command, name: &str) -> Option<PathBuf> {
        cmd.get_envs()
            .find(|(key, _)| *key == name)?
            .1
            .map(PathBuf::from)
    }

    #[test]
    fn profile_environments_leave_real_home_and_auth_alone() {
        let data = tempfile::tempdir().unwrap();
        for (kind, key) in [
            ("firefox", "PUFFIN_FIREFOX_PROFILE"),
            ("t3", "T3CODE_HOME"),
            ("editor", "XDG_DATA_HOME"),
            ("calculator", "XDG_CONFIG_HOME"),
        ] {
            let mut original = Command::new("dummy");
            scoped(kind, "", 0)
                .set_profile(&mut original, data.path(), None)
                .unwrap();
            assert!(original.get_envs().next().is_none());
            let mut cmd = Command::new("dummy");
            let scoped = scoped(kind, "office", 1);
            scoped.set_profile(&mut cmd, data.path(), None).unwrap();
            let profile = scoped.profile(data.path()).unwrap();
            assert!(env(&cmd, key).unwrap().starts_with(&profile));
            assert_eq!(env(&cmd, "HOME"), None);
            if kind == "t3" {
                assert!(env(&cmd, "XDG_CONFIG_HOME").unwrap().starts_with(&profile));
                assert_eq!(env(&cmd, "XDG_DATA_HOME"), None);
            }
        }
    }

    #[test]
    fn qa_profiles_only_seed_the_local_browser_fixture() {
        let dir = tempfile::tempdir().unwrap();
        let base = dir.path();
        let data = base.join("data");
        fs::create_dir(base.join("firefox")).unwrap();
        fs::write(base.join("firefox/user.js"), "QA fixture").unwrap();
        fs::write(base.join("firefox/cookies.sqlite"), "private").unwrap();
        let mut cmd = Command::new("dummy");
        scoped("firefox", "test", 0)
            .set_profile(&mut cmd, &data, Some(base))
            .unwrap();
        let profile = env(&cmd, "PUFFIN_FIREFOX_PROFILE").unwrap();
        assert!(profile.starts_with(&data));
        assert_eq!(
            fs::read_to_string(profile.join("user.js")).unwrap(),
            "QA fixture"
        );
        assert!(!profile.join("cookies.sqlite").exists());
        scoped("t3", "test", 0)
            .set_profile(&mut cmd, &data, Some(base))
            .unwrap();
        assert!(env(&cmd, "HOME").unwrap().starts_with(base));
        assert!(env(&cmd, "T3CODE_HOME").unwrap().starts_with(&data));
    }
}

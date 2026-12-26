//! Resolve a real terminal without running a host desktop opener.
use super::files::runnable;
use serde::Deserialize;

use std::{
    borrow::Cow,
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
    process::Command,
};

#[derive(Clone, Debug, Default, Deserialize, PartialEq, Eq)]
pub(super) struct Terminal {
    pub binary: PathBuf,
    #[serde(default)]
    args: Vec<String>,
    source: Option<PathBuf>,
    source_stamp: Option<(u64, u64, i64, i64)>,
    execute: Option<String>,
}

fn launcher(path: PathBuf) -> Terminal {
    Terminal {
        binary: path,
        ..Terminal::default()
    }
}

impl Terminal {
    fn driver(&self) -> &str {
        if self.binary.ends_with(".local/opt/puffin/foot/launch") {
            "foot"
        } else {
            self.binary.file_name().and_then(|name| name.to_str()).unwrap_or("")
        }
    }

    fn available(&self, run_command: bool) -> bool {
        let current = self.source.as_ref().is_none_or(|path| {
            self.source_stamp.is_some_and(|stamp| {
                path.metadata()
                    .is_ok_and(|meta| stamp == (meta.dev(), meta.ino(), meta.ctime(), meta.ctime_nsec()))
            })
        });

        current
            && self.binary.is_absolute()
            && runnable(&self.binary)
            && (!run_command || !self.command_flags().is_empty() || self.execute.is_some())
    }

    fn command_flags(&self) -> &'static [&'static str] {
        match self.driver() {
            "xfce4-terminal" => &["--hold", "--execute"],
            "foot" | "kitty" => &["--hold", "--"],
            "alacritty" | "konsole" => &["--hold", "-e"],
            "gnome-terminal" => &["--wait", "--"],
            "xterm" => &["-hold", "-e"],
            _ => &[],
        }
    }

    pub(super) fn prepare(&self, command: &mut Command, kind: &str, run_command: bool) -> Cow<'static, [&'static str]> {
        command.args(
            self.args
                .iter()
                .filter(|argument| self.driver() != "kitty" || !matches!(argument.as_str(), "--single-instance" | "-1")),
        );

        if self.driver() == "xfce4-terminal" {
            command.arg("--disable-server");
        }

        if matches!(self.driver(), "xfce4-terminal" | "foot")
            && let Some(cwd) = command.get_current_dir()
        {

            let mut option = std::ffi::OsString::from("--working-directory=");

            option.push(cwd);
            command.arg(option);

        }

        if !run_command {
            return Cow::Borrowed(&[]);
        }

        let mut flags = Cow::Borrowed(self.command_flags());

        if flags.is_empty()
            && let Some(arg) = &self.execute
            && !arg.is_empty()
        {
            command.arg(arg);
        }

        match kind {
            "codex" => flags.to_mut().push("codex"),
            "opencode" => flags.to_mut().push("opencode"),
            _ => {}
        }

        flags
    }
}

pub(super) fn resolve(
    home: &Path,
    kind: &str,
    run_command: bool,
    preferred: Option<&Terminal>,
    installed: &[Terminal],
) -> Option<Terminal> {
    let bin = Path::new("/usr/bin");
    let private = || launcher(home.join(".local/opt/puffin/foot/launch"));
    let xfce = || launcher(bin.join("xfce4-terminal"));
    let override_kind = (kind == "opencode")
        .then(|| std::env::var("NOOKEN_OPENCODE_TERMINAL").ok())
        .flatten();

    if override_kind.as_deref() == Some("xfce") && xfce().available(run_command) {
        return Some(xfce());
    }

    if kind == "opencode" && override_kind.as_deref() != Some("xfce") && private().available(run_command) {
        return Some(private());
    }

    if override_kind.as_deref() == Some("foot") {

        let foot = launcher(bin.join("foot"));

        if foot.available(run_command) {
            return Some(foot);
        }

    }

    if let Some(terminal) = preferred.filter(|value| value.available(run_command)) {
        return Some(terminal.clone());
    }

    ["xfce4-terminal", "foot", "kitty", "konsole", "alacritty", "gnome-terminal", "xterm"]
        .into_iter()
        .map(|name| launcher(bin.join(name)))
        .chain(std::iter::once(private()))
        .find(|value| value.available(run_command))
        .or_else(|| installed.iter().find(|value| value.available(run_command)).cloned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, os::unix::fs::PermissionsExt};

    #[test]
    fn uses_the_configured_executable_and_matching_terminal_arguments() {
        let home = tempfile::tempdir().unwrap();
        let mut configured = launcher(home.path().join("kitty"));

        fs::write(&configured.binary, "").unwrap();

        let mode = fs::Permissions::from_mode(0o700);

        fs::set_permissions(&configured.binary, mode).unwrap();
        configured.args.extend(["--single-instance".into(), "--title=Island".into()]);

        let terminal = resolve(home.path(), "terminal", false, Some(&configured), &[]).unwrap();

        assert_eq!(terminal.binary, configured.binary);

        let mut cmd = Command::new(&terminal.binary);

        cmd.current_dir(home.path());

        assert!(terminal.prepare(&mut cmd, "terminal", false).is_empty());
        assert!(cmd.get_args().eq(["--title=Island"]));

        let mut agent = Command::new(&terminal.binary);

        assert_eq!(terminal.prepare(&mut agent, "codex", true).as_ref(), ["--hold", "--", "codex"]);

        fs::remove_file(&configured.binary).unwrap();

        assert!(!configured.available(false));
    }
}

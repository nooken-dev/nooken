//! One-way status feed for a single managed OpenCode terminal. An observer
//! lives only as long as its compositor client, regardless of screen number.
//! Neither side accepts text or has any authority to answer a question.
use rustix::fs::{Access, AtFlags, CWD, Mode, OFlags, accessat, mkfifoat};
use serde_json::{Value, json};
use std::{
    collections::VecDeque,
    ffi::OsStr,
    fs::{self, File},
    io::{self, Read},
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
    process::Command,
};

// Keep this aligned with linux/install-agents.sh. Other CLI releases may
// interpret the plugin protocol or --standalone differently.
const MANAGED: &str = ".local/opt/puffin/opencode-2.5.1/opencode";

fn managed(home: &Path, search: &OsStr) -> bool {
    let expected = home.join(MANAGED);
    for dir in std::env::split_paths(search) {
        if !dir.is_absolute() {
            return false;
        }
        let binary = dir.join("opencode");
        if binary.is_file() {
            return accessat(CWD, &binary, Access::EXEC_OK, AtFlags::EACCESS).is_ok()
                && binary.canonicalize().is_ok_and(|path| path == expected);
        }
    }
    false
}

fn identify(command: &mut Command, kind: &str, token: &str) {
    if matches!(kind, "codex" | "opencode" | "t3") {
        // An opt-in MCP helper can identify its own live window without guessing
        // from a title or a screen slot. This is an identifier, not a secret.
        command.env("PUFFIN_CLIENT_TOKEN", token);
    } else {
        command.env_remove("PUFFIN_CLIENT_TOKEN");
    }
}

/// Failure to set up the optional plugin must not block an ordinary launch.
/// Never override existing inline configuration or another CLI on PATH.
pub(super) fn configure(
    command: &mut Command,
    kind: &str,
    home: &Path,
    token: &str,
) -> Option<Activity> {
    identify(command, kind, token);
    if kind != "opencode"
        || std::env::var_os("PUFFIN_OPENCODE_EVENTS")?.as_os_str() != "1"
        || std::env::var_os("OPENCODE_CONFIG_CONTENT").is_some()
        || !managed(home, &std::env::var_os("PATH")?)
    {
        return None;
    }
    Activity::install(command, &dirs::runtime_dir()?).ok()
}

struct Files(PathBuf);

impl Drop for Files {
    fn drop(&mut self) {
        // Only remove the known paths created by this launch.
        let _ = fs::remove_file(self.0.join("events"));
        let _ = fs::remove_file(self.0.join("plugin/server.js"));
        let _ = fs::remove_dir(self.0.join("plugin"));
        let _ = fs::remove_dir(&self.0);
    }
}

pub(super) struct Activity {
    _files: Files,
    input: File,
    serial: u64,
    recent: VecDeque<&'static str>,
}

impl Activity {
    fn install(command: &mut Command, runtime: &Path) -> io::Result<Self> {
        if !runtime.is_absolute() || runtime.to_str().is_none() {
            return Err(io::ErrorKind::InvalidInput.into());
        }
        let path = runtime.join(format!("puffin-client-{}", uuid::Uuid::new_v4().simple()));
        fs::DirBuilder::new().mode(0o700).create(&path)?;
        let files = Files(path);
        let plugin = files.0.join("plugin");
        fs::create_dir(&plugin)?;
        fs::write(plugin.join("server.js"), include_bytes!("opencode.js"))?;
        let fifo = files.0.join("events");
        mkfifoat(CWD, &fifo, Mode::RUSR | Mode::WUSR)?;
        let input = fs::OpenOptions::new()
            .read(true)
            .custom_flags((OFlags::NONBLOCK | OFlags::NOFOLLOW).bits() as i32)
            .open(&fifo)?;
        // Commit arguments only after the observer has been created. The
        // standard shared server would mix events from different computers.
        command.arg("--standalone").env(
            "OPENCODE_CONFIG_CONTENT",
            json!({"plugins":[plugin]}).to_string(),
        );
        Ok(Self {
            _files: files,
            input,
            serial: 0,
            recent: VecDeque::with_capacity(8),
        })
    }

    // A fast tool may start and finish between compositor snapshots.
    // Preserve only bounded category names so a missed poll can catch up.
    fn push(&mut self, activity: &'static str) {
        if self.recent.len() == 8 {
            self.recent.pop_front();
        }
        self.recent.push_back(activity);
        self.serial += 1;
    }

    pub(super) fn poll(&mut self) {
        // At most one bounded read per Wayland pump. The reader stays open
        // even if OpenCode reloads the plugin during a configuration change.
        let mut markers = [0u8; 128];
        let Ok(count) = self.input.read(&mut markers) else {
            return;
        };
        if count == 0
            && !matches!(
                self.recent.back().copied(),
                None | Some("done" | "failed" | "idle")
            )
        {
            // Xfce --hold keeps the window open after a CLI exit or crash.
            self.push("idle");
        }
        for marker in &markers[..count] {
            let next = match marker {
                b'T' => "think",
                b'?' => "question",
                b'S' => "search",
                b'R' => "read",
                b'E' => "edit",
                b'C' => "command",
                b'W' => "web",
                b'U' => "tool",
                b'A' => "reply",
                b'D' => "done",
                b'F' => "failed",
                b'I' => "idle",
                _ => continue,
            };
            self.push(next);
        }
    }

    pub(super) fn summary(&self) -> Option<Value> {
        self.recent
            .back()
            .map(|activity| json!({"activity":activity,"serial":self.serial,"recent":self.recent}))
    }
}

#[cfg(test)]
#[path = "agent_tests.rs"]
mod tests;

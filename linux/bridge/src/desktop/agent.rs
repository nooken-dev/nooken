//! Per-session status for one managed OpenCode terminal. The only request
//! back to the TUI is a launch-local worker number to navigate to.
use rustix::fs::{Access, AtFlags, CWD, Mode, OFlags, accessat, mkfifoat};
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, VecDeque},
    ffi::OsStr,
    fs::{self, File},
    io::{self, Read, Write},
    os::unix::fs::{DirBuilderExt, FileTypeExt, OpenOptionsExt},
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
    if matches!(kind, "codex" | "opencode" | "t3" | "claude") {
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
        let _ = fs::remove_file(self.0.join("select"));
        let _ = fs::remove_file(self.0.join("plugin/server.js"));
        let _ = fs::remove_file(self.0.join("plugin/tui.js"));
        let _ = fs::remove_dir(self.0.join("plugin"));
        let _ = fs::remove_dir(&self.0);
    }
}

#[derive(Default)]
struct History {
    serial: u64,
    recent: VecDeque<&'static str>,
}

impl History {
    // A fast tool may start and finish between compositor snapshots.
    fn push(&mut self, next: &'static str) -> bool {
        if self.recent.back() == Some(&next) {
            return false;
        }
        if self.recent.len() == 8 {
            self.recent.pop_front();
        }
        self.recent.push_back(next);
        self.serial += 1;
        true
    }
}

#[derive(Default)]
struct Worker {
    history: History,
    parent: u32,
    tab: u32,
}

pub(super) struct Activity {
    files: Files,
    input: File,
    line: Vec<u8>,
    workers: BTreeMap<u32, Worker>,
    selected: u32,
    active: Vec<(u32, &'static str)>,
    aggregate: History,
}

const FIFO_FLAGS: i32 = (OFlags::NONBLOCK.bits() | OFlags::NOFOLLOW.bits()) as i32;
const MAX_LINE: usize = 1 + 3 * (1 + 10); // marker and three space-separated u32s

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
        // OpenCode 2.5.1 discovers the TUI entry through its server plugin.
        fs::write(
            plugin.join("server.js"),
            b"export default {id:'puffin-bay', setup(){}}\n",
        )?;
        fs::write(plugin.join("tui.js"), include_bytes!("opencode.js"))?;
        let fifo = files.0.join("events");
        mkfifoat(CWD, &fifo, Mode::RUSR | Mode::WUSR)?;
        mkfifoat(CWD, files.0.join("select"), Mode::RUSR | Mode::WUSR)?;
        let input = fs::OpenOptions::new()
            .read(true)
            .custom_flags(FIFO_FLAGS)
            .open(&fifo)?;
        // Commit arguments only after the observer has been created. The
        // standard shared server would mix events from different computers.
        command.arg("--standalone").env(
            "OPENCODE_CONFIG_CONTENT",
            json!({"plugins":[plugin]}).to_string(),
        );
        Ok(Self {
            files,
            input,
            line: Vec::new(),
            workers: BTreeMap::new(),
            selected: 0,
            active: Vec::new(),
            aggregate: History::default(),
        })
    }

    pub(super) fn select_worker(&self, id: &str) -> bool {
        let Ok(number) = id.parse::<u32>() else {
            return false;
        };
        let Some(worker) = self.workers.get(&number) else {
            return false;
        };
        if number.to_string() != id || worker.history.recent.back() == Some(&"idle") {
            return false;
        }
        // Opening for each click also tests that a live TUI is listening.
        let Ok(mut fifo) = fs::OpenOptions::new()
            .write(true)
            .custom_flags(FIFO_FLAGS)
            .open(self.files.0.join("select"))
        else {
            return false;
        };
        fifo.metadata().is_ok_and(|m| m.file_type().is_fifo())
            && fifo.write_all(&number.to_le_bytes()).is_ok()
    }

    fn record(&mut self) {
        let Ok(line) = std::str::from_utf8(&self.line) else {
            return;
        };
        let mut fields = line.split(' ');
        let marker = fields.next().unwrap_or_default();
        let mut number = || fields.next()?.parse::<u32>().ok();
        let (Some(id), Some(parent), Some(tab)) = (number(), number(), number()) else {
            return;
        };
        if fields.next().is_some() {
            return;
        }
        if marker == "@" {
            self.selected = id;
            return;
        }
        if id == 0 || id == parent {
            return;
        }
        let next = match marker {
            "H" => "ready",
            "T" => "think",
            "?" => "question",
            "S" => "search",
            "R" => "read",
            "E" => "edit",
            "C" => "command",
            "W" => "web",
            "U" => "tool",
            "A" => "reply",
            "D" => "done",
            "F" => "failed",
            "I" => "idle",
            _ => return,
        };
        let worker = self.workers.entry(id).or_default();
        worker.parent = parent;
        worker.tab = tab;
        if !worker.history.push(next) {
            return; // Tab reordering does not represent a new action.
        }

        // Preserve the single-window view. A sibling finishing cannot
        // obscure an outstanding question or the next most recent run.
        self.active.retain(|&(old, _)| old != id);
        if !matches!(next, "ready" | "done" | "failed" | "idle") {
            self.active.push((id, next));
        }
        let aggregate = if self.active.iter().any(|&(_, state)| state == "question") {
            "question"
        } else {
            self.active.last().map_or(next, |&(_, state)| state)
        };
        self.aggregate.push(aggregate);
    }

    pub(super) fn poll(&mut self) {
        // At most one bounded read per Wayland pump. The reader stays open
        // even if OpenCode reloads the plugin during a configuration change.
        let mut buffer = [0u8; 4096];
        let Ok(count) = self.input.read(&mut buffer) else {
            return;
        };
        if count == 0 {
            // Xfce --hold keeps the window open after a CLI exit or crash.
            self.line.clear();
            self.selected = 0;
            self.active.clear();
            for worker in self.workers.values_mut() {
                if !matches!(
                    worker.history.recent.back().copied(),
                    Some("done" | "failed" | "idle")
                ) {
                    worker.history.push("idle");
                    self.aggregate.push("idle");
                }
            }
        }
        // Each atomic write contains one marker and three u32 values.
        // Bound partial lines and resynchronize on the next newline.
        for &byte in &buffer[..count] {
            if byte == b'\n' {
                if self.line.len() <= MAX_LINE {
                    self.record();
                }
                self.line.clear();
            } else if self.line.len() <= MAX_LINE {
                self.line.push(byte);
            }
        }
    }

    pub(super) fn summary(&self) -> Option<Value> {
        let activity = self.aggregate.recent.back()?;
        let mut workers = Vec::with_capacity(self.workers.len());
        for (&id, worker) in &self.workers {
            let parent = if worker.parent == 0 {
                String::new()
            } else {
                worker.parent.to_string()
            };
            workers.push(json!({
                "id": id.to_string(), "parent": parent, "tab": worker.tab,
                "selected": self.selected == id, "activity": worker.history.recent.back(),
                "serial": worker.history.serial, "recent": worker.history.recent
            }));
        }
        Some(json!({"activity":activity,"serial":self.aggregate.serial,
            "recent":self.aggregate.recent,"workers":workers}))
    }
}

#[cfg(test)]
#[path = "agent_tests.rs"]
mod tests;

//! Per-session status, navigation and permission replies for one managed
//! OpenCode terminal. The client resolves each launch-local request number.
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

// Keep this aligned with platform/linux/install-agents.sh. Other CLI releases may
// interpret the plugin protocol or --standalone differently.
const MANAGED: &str = ".local/opt/puffin/opencode-2.5.1/opencode";

pub(super) fn chat_title(title: &str) -> String {
    title
        .trim()
        .split(['\r', '\n', '\u{2028}', '\u{2029}'])
        .next()
        .unwrap_or_default()
        .trim()
        .chars()
        .filter(|c| !c.is_control() && !matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}'))
        .take(160)
        .collect()
}

pub(super) fn agent_identifier(value: &str) -> Option<&str> {
    let value = value.trim();

    (!value.is_empty() && value.len() <= 128 && value.bytes().all(|byte| byte.is_ascii_alphanumeric() || b"-_.:/+@".contains(&byte)))
        .then_some(value)
}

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
        // The MCP helper can identify its own live window without guessing
        // from a title or a screen slot. This is an identifier, not a secret.
        command.env("PUFFIN_CLIENT_TOKEN", token);
    } else {
        command.env_remove("PUFFIN_CLIENT_TOKEN");
    }
}

/// The managed client can use this game's MCP server independently of activity reporting.
/// Preserve explicit inline configuration and other CLI versions on PATH.
pub(super) fn configure(command: &mut Command, kind: &str, home: &Path, token: &str) -> Option<Activity> {
    identify(command, kind, token);

    if kind != "opencode"
        || std::env::var_os("OPENCODE_CONFIG_CONTENT").is_some()
        || !managed(home, &std::env::var_os("PATH")?)
    {
        return None;
    }

    let activity = if std::env::var_os("PUFFIN_OPENCODE_EVENTS").is_some_and(|value| value == "1") {
        dirs::runtime_dir().and_then(|runtime| Activity::install(command, &runtime).ok())
    } else {
        None
    };

    if let Some(path) = std::env::var_os("PUFFIN_MCP_COMMAND") {
        attach_mcp(command, Path::new(&path));
    }

    activity
}

fn attach_mcp(command: &mut Command, adapter: &Path) {
    if !adapter.is_absolute() || !adapter.is_file() || adapter.to_str().is_none() {
        return;
    }

    let mut config = command
        .get_envs()
        .find_map(|(name, value)| (name == "OPENCODE_CONFIG_CONTENT").then_some(value).flatten())
        .and_then(|value| serde_json::from_str::<Value>(value.to_str()?).ok())
        .unwrap_or_else(|| json!({}));
    config["mcp"] = json!({
        "puffin-bay": {"type": "local", "command": ["/bin/bash", adapter], "enabled": true}
    });
    command.env("OPENCODE_CONFIG_CONTENT", config.to_string());
}

struct Files(PathBuf);

impl Drop for Files {
    fn drop(&mut self) {
        // Only remove the known paths created by this launch.
        let _ = fs::remove_file(self.0.join("events"));
        let _ = fs::remove_file(self.0.join("select"));
        let _ = fs::remove_file(self.0.join("permission"));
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
    title: String,
    model: Option<String>,
    permission: Option<Permission>,
}

#[derive(serde::Deserialize)]
struct WorkerDetails(String, Option<(u32, String)>, #[serde(default)] Option<String>);

struct Permission {
    number: u32,
    prompt: String,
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
const MAX_LINE: usize = 2304; // Status, IDs and bounded metadata fit in one atomic FIFO write.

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
        fs::write(plugin.join("server.js"), b"export default {id:'puffin-bay', setup(){}}\n")?;
        fs::write(plugin.join("tui.js"), include_bytes!("../../scripts/desktop/opencode.js"))?;

        let fifo = files.0.join("events");

        mkfifoat(CWD, &fifo, Mode::RUSR | Mode::WUSR)?;
        mkfifoat(CWD, files.0.join("select"), Mode::RUSR | Mode::WUSR)?;
        mkfifoat(CWD, files.0.join("permission"), Mode::RUSR | Mode::WUSR)?;

        let input = fs::OpenOptions::new().read(true).custom_flags(FIFO_FLAGS).open(&fifo)?;

        // Commit arguments only after the observer has been created. The
        // standard shared server would mix events from different computers.
        command
            .arg("--standalone")
            .env("OPENCODE_CONFIG_CONTENT", json!({"plugins":[plugin]}).to_string());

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

        self.send("select", &number.to_le_bytes())
    }

    pub(super) fn answer_permission(&self, worker: &str, request: &str, approve: bool) -> bool {
        let (Ok(worker_id), Ok(request_id)) = (worker.parse::<u32>(), request.parse::<u32>()) else {
            return false;
        };

        if worker_id.to_string() != worker
            || request_id.to_string() != request
            || !self
                .workers
                .get(&worker_id)
                .and_then(|w| w.permission.as_ref())
                .is_some_and(|pending| pending.number == request_id)
        {
            return false;
        }

        let mut packet = [0; 12];

        packet[..4].copy_from_slice(&worker_id.to_le_bytes());
        packet[4..8].copy_from_slice(&request_id.to_le_bytes());
        packet[8..].copy_from_slice(&(if approve { 1u32 } else { 2u32 }).to_le_bytes());
        self.send("permission", &packet)
    }

    fn send(&self, name: &str, data: &[u8]) -> bool {
        // Opening for each click also tests that a live TUI is listening.
        let Ok(mut fifo) = fs::OpenOptions::new()
            .write(true)
            .custom_flags(FIFO_FLAGS)
            .open(self.files.0.join(name))
        else {
            return false;
        };

        fifo.metadata().is_ok_and(|m| m.file_type().is_fifo()) && fifo.write_all(data).is_ok()
    }

    fn record(&mut self) {
        let Ok(line) = std::str::from_utf8(&self.line) else {
            return;
        };

        let mut fields = line.splitn(5, ' ');
        let marker = fields.next().unwrap_or_default();
        let mut number = || fields.next()?.parse::<u32>().ok();

        let (Some(id), Some(parent), Some(tab)) = (number(), number(), number()) else {
            return;
        };

        let (title, permission, model) = if let Some(metadata) = fields.next() {

            let Ok(WorkerDetails(title, approval, model)) = serde_json::from_str::<WorkerDetails>(metadata) else {
                return;
            };

            let permission = match approval {
                None => None,

                Some((number, prompt)) if marker == "?" && number > 0 && !prompt.is_empty() && prompt.len() <= 1024 => {
                    Some(Permission { number, prompt })
                }

                _ => return,
            };

            (
                chat_title(&title),
                permission,
                model.as_deref().and_then(agent_identifier).map(str::to_owned),
            )

        } else {
            (String::new(), None, None)
        };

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
        worker.title = title;
        worker.model = model;
        worker.permission = permission;

        if !worker.history.push(next) {
            return; // Metadata and tab order can change independently of activity.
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

                worker.permission = None;

                if !matches!(worker.history.recent.back().copied(), Some("done" | "failed" | "idle")) {

                    worker.history.push("idle");
                    self.aggregate.push("idle");

                }

            }

        }

        // Each atomic write contains one status or navigation update.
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

            let mut info = json!({
                "id": id.to_string(), "parent": parent, "tab": worker.tab,
                "selected": self.selected == id, "activity": worker.history.recent.back(),
                "serial": worker.history.serial, "recent": worker.history.recent
            });

            if !worker.title.is_empty() {
                info["title"] = json!(worker.title);
            }

            if let Some(model) = &worker.model {

                info["model"] = json!(model);
                info["harness"] = json!("opencode");

            }

            if let Some(pending) = &worker.permission {
                info["permission"] = json!({"request":pending.number.to_string(), "prompt":pending.prompt});
            }

            workers.push(info);

        }

        Some(json!({"activity":activity,"serial":self.aggregate.serial,
            "recent":self.aggregate.recent,"workers":workers}))
    }
}

#[cfg(test)]
#[path = "agent_tests.rs"]
mod tests;

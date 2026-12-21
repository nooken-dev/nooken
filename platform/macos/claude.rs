//! Let Terminal launch the real CLI under the user's login environment. Never
//! type commands into an existing shell or borrow an already open window.
use crate::claude::Observer;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs,
    io::{self, Write},
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
};

#[derive(Default)]
pub(super) struct Launches {
    pending: Option<Launch>,
    terminals: HashMap<String, Launch>,
    native: Vec<Launch>,
}

struct Launch {
    script: PathBuf,
    observer: Option<Observer>,
}

impl Drop for Launch {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.script);
        if let Some(dir) = self.script.parent() {
            let _ = fs::remove_dir(dir);
        }
    }
}

fn quote(value: &str) -> String {
    format!("'{}'", value.replace('\'', "'\\''"))
}

impl Launch {
    fn new(folder: &str, resume: bool, observe: bool) -> io::Result<Self> {
        if !Path::new(folder).is_absolute() || !Path::new(folder).is_dir() {
            return Err(io::Error::other(
                "Choose an existing project folder for Claude Code.",
            ));
        }
        let dir = PathBuf::from(format!(
            "/tmp/puffin-terminal-{}",
            uuid::Uuid::new_v4().simple()
        ));
        fs::DirBuilder::new().mode(0o700).create(&dir)?;
        let launch = Self {
            script: dir.join("Claude Code.command"),
            observer: if observe { Observer::start() } else { None },
        };
        let mut file = fs::OpenOptions::new()
            .create_new(true)
            .write(true)
            .mode(0o700)
            .open(&launch.script)?;
        let mut args = String::new();
        if let Some(observer) = &launch.observer {
            args.push_str(&format!(
                " --settings {}",
                quote(&observer.settings().to_string_lossy())
            ));
        }
        if resume {
            args.push_str(" --resume");
        }
        // Resolve the executable before entering the project. A login shell
        // picks up PATH and CLAUDE_CONFIG_DIR even when Godot came from Finder.
        writeln!(
            file,
            r#"#!/bin/zsh -l
/bin/rm -f -- "$0"
/bin/rmdir -- "$0:h" 2>/dev/null
export PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"
cli="$(whence -p claude)"
if [[ "$cli" != /* || ! -x "$cli" ]]; then
    echo 'Install Claude Code from https://code.claude.com/docs/en/setup and try again.'
    exit 1
fi
cd -- {} || exit 1
exec "$cli"{}"#,
            quote(folder),
            args
        )?;
        Ok(launch)
    }
}

impl Launches {
    pub(super) fn request(
        &mut self,
        action: &str,
        argument: &str,
    ) -> Result<Option<String>, String> {
        if !matches!(action, "launch" | "native_open") {
            return Ok(None);
        }
        if action == "launch" {
            self.pending = None;
        }
        let Ok(input) = serde_json::from_str::<Value>(argument) else {
            return Ok(None);
        };
        if input["kind"] != "claude" {
            return Ok(None);
        }
        let folder = input["folder"]
            .as_str()
            .ok_or("Choose a Claude Code project folder.")?;
        let launch = Launch::new(folder, input["resume"] == true, action == "launch")
            .map_err(|e| e.to_string())?;
        let prepared = json!({"kind":"claude","command":launch.script}).to_string();
        if action == "launch" {
            self.pending = Some(launch);
        } else {
            self.native.retain(|entry| entry.script.exists());
            self.native.push(launch);
        }
        Ok(Some(prepared))
    }

    pub(super) fn observe(&mut self, action: &str, reply: &mut Value) {
        match action {
            "cancel_launch" => self.pending = None,
            "launch" if reply.get("error").is_some() => self.pending = None,
            "launch_status" if reply["pending"] != true => {
                if let (Some(launch), Some(token)) = (self.pending.take(), reply["token"].as_str())
                {
                    self.terminals.insert(token.to_owned(), launch);
                }
            }
            "info" | "bind" if !self.terminals.is_empty() => {
                if action == "bind" {
                    self.update(reply);
                } else if let Some(monitors) = reply["monitors"].as_array_mut() {
                    for monitor in monitors {
                        self.update(monitor);
                    }
                }
            }
            _ => {}
        }
    }

    fn update(&mut self, info: &mut Value) {
        let Some(token) = info["token"].as_str() else {
            return;
        };
        if info["state"] == "closed" {
            self.terminals.remove(token);
            return;
        }
        let Some(launch) = self.terminals.get_mut(token) else {
            return;
        };
        info["kind"] = json!("claude");
        info["title"] = json!("Claude Code");
        info["computer"] = json!("");
        if let Some(observer) = &mut launch.observer {
            observer.poll();
            if let Some(snapshot) = observer.summary() {
                info["agent_activity"] = snapshot;
            }
        }
    }
}

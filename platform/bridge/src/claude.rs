//! Native Claude Code launches share the user's CLI installation and profile.
//! No account, transcript, command output or project file is read by this observer.
use serde_json::{Value, json};
use std::{
    collections::VecDeque,
    fs, io,
    os::unix::{fs::DirBuilderExt, net::UnixDatagram},
    path::{Path, PathBuf},
};

pub(crate) fn profile() -> Result<PathBuf, String> {
    if let Some(path) = std::env::var_os("CLAUDE_CONFIG_DIR").filter(|v| !v.is_empty()) {
        let dir = PathBuf::from(path);
        if dir.is_absolute() {
            return Ok(dir);
        }
        return Err("CLAUDE_CONFIG_DIR must be an absolute directory.".into());
    }
    dirs::home_dir()
        .map(|dir| dir.join(".claude"))
        .ok_or("No Claude Code home directory.".into())
}

// Finder apps inherit a shorter PATH than a terminal. Include the supported
// installer locations for both the CLI and any Node-based MCP commands.
pub(crate) fn cli() -> Result<std::process::Command, String> {
    use std::env;
    let home = dirs::home_dir().ok_or("No home directory for Claude Code.")?;
    let search = env::var_os("PATH").unwrap_or_default();
    let executable =
        binary(&home, &search).ok_or("Install Claude Code for this user and reopen Puffin Bay.")?;
    let mut command = std::process::Command::new(executable);
    let mut dirs: Vec<_> = env::split_paths(&search)
        .filter(|path| path.is_absolute())
        .collect();
    for path in [
        home.join(".local/bin"),
        "/opt/homebrew/bin".into(),
        "/usr/local/bin".into(),
        "/usr/bin".into(),
        "/bin".into(),
    ] {
        if !dirs.contains(&path) {
            dirs.push(path);
        }
    }
    command.env(
        "PATH",
        env::join_paths(dirs).map_err(|_| "Check your executable search path.")?,
    );
    command.env_remove("CLAUDECODE");
    Ok(command)
}

pub(crate) fn binary(home: &Path, search: &std::ffi::OsStr) -> Option<PathBuf> {
    use std::os::unix::fs::PermissionsExt;
    let wsl = std::env::var_os("WSL_DISTRO_NAME").is_some();
    std::env::split_paths(search)
        .chain([
            home.join(".local/bin"),
            "/opt/homebrew/bin".into(),
            "/usr/local/bin".into(),
            "/usr/bin".into(),
        ])
        .filter(|dir| dir.is_absolute() && !(wsl && dir.starts_with("/mnt")))
        .map(|dir| dir.join("claude"))
        .find(|path| {
            path.metadata()
                .is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
        })
}

#[derive(Default)]
struct Worker {
    key: String,
    model: Option<String>,
    serial: u64,
    recent: VecDeque<&'static str>,
}

impl Worker {
    fn push(&mut self, action: &'static str) {
        if self.recent.back() == Some(&action) {
            return;
        }
        if self.recent.len() == 8 {
            self.recent.pop_front();
        }
        self.recent.push_back(action);
        self.serial += 1;
    }
}

struct Folder(PathBuf);
impl Drop for Folder {
    fn drop(&mut self) {
        for file in ["activity", "observe.py", "hooks.json"] {
            let _ = fs::remove_file(self.0.join(file));
        }
        let _ = fs::remove_dir(&self.0);
    }
}

pub(crate) struct Observer {
    socket: UnixDatagram,
    dir: Folder,
    workers: Vec<Worker>,
    overall: Worker,
}

impl Observer {
    pub(crate) fn start() -> Option<Self> {
        if std::env::var_os("PUFFIN_CLAUDE_EVENTS").is_some_and(|v| v == "0")
            || !Path::new("/usr/bin/python3").is_file()
        {
            return None;
        }
        #[cfg(target_os = "macos")]
        if !Path::new("/Library/Developer/CommandLineTools/usr/bin/python3").is_file()
            && !Path::new("/Applications/Xcode.app/Contents/Developer/usr/bin/python3").is_file()
        {
            return None; // Avoid the developer tools installer on Macs without Python.
        }
        Self::create().ok()
    }

    fn create() -> io::Result<Self> {
        // Short ASCII path fits sockaddr_un and needs no shell interpolation
        // of user-controlled filenames. mkdir is exclusive and owner-only.
        let path = PathBuf::from(format!(
            "/tmp/puffin-claude-{}",
            uuid::Uuid::new_v4().simple()
        ));
        fs::DirBuilder::new().mode(0o700).create(&path)?;
        let dir = Folder(path);
        let socket = UnixDatagram::bind(dir.0.join("activity"))?;
        socket.set_nonblocking(true)?;
        let helper = dir.0.join("observe.py");
        fs::write(&helper, include_bytes!("../scripts/claude/claude_hook.py"))?;
        let python = if cfg!(target_os = "macos")
            && Path::new("/Library/Developer/CommandLineTools/usr/bin/python3").is_file()
        {
            "/Library/Developer/CommandLineTools/usr/bin/python3"
        } else {
            "/usr/bin/python3"
        };
        let command = format!(
            "if [ -S {0}/activity ]; then {python} -I -B {0}/observe.py; fi",
            dir.0.display()
        );
        let mut hooks = json!({});
        for name in [
            "SessionStart",
            "UserPromptSubmit",
            "PreToolUse",
            "PostToolUse",
            "PostToolUseFailure",
            "PermissionRequest",
            "Notification",
            "SubagentStart",
            "SubagentStop",
            "Stop",
            "StopFailure",
            "SessionEnd",
        ] {
            hooks[name] = json!([{"hooks":[{"type":"command","command":command,"timeout":3}]}]);
        }
        fs::write(dir.0.join("hooks.json"), json!({"hooks":hooks}).to_string())?;
        Ok(Self {
            socket,
            dir,
            workers: vec![Worker {
                key: "-".into(),
                ..Worker::default()
            }],
            overall: Worker::default(),
        })
    }

    pub(crate) fn settings(&self) -> PathBuf {
        self.dir.0.join("hooks.json")
    }

    pub(crate) fn poll(&mut self) {
        let mut msg = [0u8; 144];
        for _ in 0..32 {
            let Ok(len) = self.socket.recv(&mut msg) else {
                break;
            };
            let Ok(text) = std::str::from_utf8(&msg[..len]) else {
                continue;
            };
            if let Some(model) = text.strip_prefix("- model ") {
                // This is metadata only. An idle terminal still has no worker.
                if !model.is_empty()
                    && model.len() <= 128
                    && model
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b"-_.:/+@[]".contains(&b))
                {
                    self.workers[0].model = Some(model.to_owned());
                }
                continue;
            }
            let Some((id, action)) = text.split_once(' ') else {
                continue;
            };
            self.record(id, action);
        }
    }

    fn record(&mut self, id: &str, action: &str) {
        const ACTIONS: &[&str] = &[
            "think", "read", "edit", "command", "web", "search", "tool", "question", "done",
            "failed", "idle",
        ];
        let Some(&next) = ACTIONS.iter().find(|&&s| s == action) else {
            return;
        };
        if id != "-" && (id.len() != 16 || !id.bytes().all(|b| b.is_ascii_hexdigit())) {
            return;
        }
        if next == "idle" && id == "-" {
            for worker in &mut self.workers {
                worker.push("idle");
            }
        } else if let Some(worker) = self.workers.iter_mut().find(|worker| worker.key == id) {
            worker.push(next);
        } else if self.workers.len() < 256 {
            let mut worker = Worker {
                key: id.to_owned(),
                ..Worker::default()
            };
            worker.push(next);
            self.workers.push(worker);
        } else {
            return;
        }
        let mut current = next;
        for worker in &self.workers {
            let Some(&last) = worker.recent.back() else {
                continue;
            };
            if last == "question" {
                current = last;
                break;
            }
            if matches!(current, "done" | "failed" | "idle")
                && !matches!(last, "done" | "failed" | "idle")
            {
                current = last;
            }
        }
        self.overall.push(current);
    }

    pub(crate) fn summary(&self) -> Option<Value> {
        let activity = self.overall.recent.back()?;
        let workers: Vec<_> = self
            .workers
            .iter()
            .enumerate()
            .filter_map(|(index, w)| {
                let status = w.recent.back()?;
                let mut info = json!({"id":(index+1).to_string(),"parent":if index==0{""}else{"1"},
                "inline":index!=0,"selected":index==0,"activity":status,
                "serial":w.serial,"recent":w.recent});
                if let Some(model) = &w.model {
                    info["model"] = json!(model);
                    info["harness"] = json!("claude");
                }
                Some(info)
            })
            .collect();
        Some(
            json!({"activity":activity,"serial":self.overall.serial,"recent":self.overall.recent,"workers":workers}),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        io::Write,
        os::unix::fs::PermissionsExt,
        process::{Command, Stdio},
    };

    #[test]
    fn claude_hooks_report_activity_and_the_model_of_the_session() {
        let mut observer = Observer::create().unwrap();
        let path = observer.settings();
        let dir = path.parent().unwrap();
        assert_eq!(
            fs::metadata(dir).unwrap().permissions().mode() & 0o777,
            0o700
        );
        let config: Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
        assert_eq!(config.as_object().unwrap().len(), 1);
        let mut emit = |mut event: Value| {
            let hook = &config["hooks"][event["hook_event_name"].as_str().unwrap()][0]["hooks"][0];
            event["prompt"] = json!("private message");
            event["tool_input"] = json!({"file_path":"private filename"});
            let mut child = Command::new("/bin/sh")
                .arg("-c")
                .arg(hook["command"].as_str().unwrap())
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .spawn()
                .unwrap();
            child
                .stdin
                .take()
                .unwrap()
                .write_all(event.to_string().as_bytes())
                .unwrap();
            let output = child.wait_with_output().unwrap();
            assert!(output.status.success() && output.stdout.is_empty());
            observer.poll();
            let report = observer.summary().unwrap_or(Value::Null);
            assert!(!report.to_string().contains("private"));
            report
        };
        assert!(
            emit(json!({"hook_event_name":"SessionStart","model":"claude-sonnet-4-6[1m]"}))
                .is_null()
        );
        let main = emit(json!({"hook_event_name":"UserPromptSubmit"}));
        assert_eq!(main["activity"], "think");
        assert_eq!(main["workers"][0]["model"], "claude-sonnet-4-6[1m]");
        assert_eq!(main["workers"][0]["harness"], "claude");
        let sub = emit(
            json!({"hook_event_name":"PreToolUse","tool_name":"Read","agent_id":"private id"}),
        );
        assert_eq!(sub["workers"][1]["activity"], "read");
        assert_eq!(sub["workers"][1]["parent"], "1");
        assert!(sub["workers"][1].get("model").is_none());
        emit(json!({"hook_event_name":"PermissionRequest"}));
        let done = emit(json!({"hook_event_name":"SubagentStop","agent_id":"private id"}));
        assert_eq!(done["workers"][1]["activity"], "done");
        assert_eq!(done["activity"], "question");
        assert_eq!(emit(json!({"hook_event_name":"Stop"}))["activity"], "done");
        let end = emit(json!({"hook_event_name":"SessionEnd"}));
        assert!(
            end["workers"]
                .as_array()
                .unwrap()
                .iter()
                .all(|w| w["activity"] == "idle")
        );
        drop(observer);
        assert!(!dir.exists());
    }
}

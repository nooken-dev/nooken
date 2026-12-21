//! GameOS is a client of the installed Codex CLI's stdio app-server. It never
//! reads account secrets. A turn only starts when the player sends a task.
use crate::jobs::{Context, hidden};
use serde_json::{Value, json};
use std::{
    env,
    io::{BufRead, BufReader, Write},
    path::{Path, PathBuf},
    process::{Child, ChildStdin, Command, Stdio},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

#[path = "codex_activity.rs"]
mod activity;
#[path = "codex_input.rs"]
mod input;
#[path = "codex_subagents.rs"]
mod subagents;
pub(crate) use input::Inbox;
#[path = "codex_context.rs"]
pub(crate) mod context;
pub use context::models;

#[cfg(windows)]
fn local_apps() -> PathBuf {
    dirs::data_local_dir().unwrap_or_default().join("Programs")
}

#[cfg(windows)]
fn known_app(candidates: &[&str]) -> Option<PathBuf> {
    candidates
        .iter()
        .map(|s| local_apps().join(s))
        .find(|p| p.is_absolute() && p.is_file())
}

#[cfg(unix)]
fn cli() -> Option<PathBuf> {
    use std::os::unix::fs::PermissionsExt;
    // WSL may inherit Windows PATH entries. Never start a Windows CLI shim
    // for a native Linux project.
    let wsl = env::var_os("WSL_DISTRO_NAME").is_some();
    env::split_paths(&env::var_os("PATH")?)
        .filter(|p| p.is_absolute() && !(wsl && p.starts_with("/mnt")))
        .map(|dir| dir.join("codex"))
        .find(|path| {
            path.metadata()
                .is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
        })
}

#[cfg(windows)]
fn cli() -> Option<PathBuf> {
    known_app(&["Codex CLI/bin/codex.exe", "OpenAI/Codex/bin/codex.exe"]).or_else(|| {
        env::split_paths(&env::var_os("PATH")?)
            .filter(|p| p.is_absolute())
            .map(|p| p.join("codex.exe"))
            .find(|p| p.is_file())
    })
}
#[cfg(windows)]
pub(crate) const T3_APPS: &[&str] = &[
    "t3code/T3 Code.exe",
    "t3code/T3 Code (Nightly).exe",
    "t3code/T3 Code (Beta).exe",
];
#[cfg(windows)]
fn t3() -> Option<PathBuf> {
    known_app(T3_APPS)
}
#[cfg(windows)]
fn editor() -> Option<PathBuf> {
    known_app(&["Zed/Zed.exe", "Microsoft VS Code/Code.exe"])
}
#[cfg(unix)]
pub fn installed() -> Value {
    // The legacy HWND desk is separate from the Wayland app picker.
    json!({"codex":cli().is_some(),"claude":crate::claude::cli().is_ok(),"t3":false,"chrome":false,"edge":false,
           "wechat":false,"editor":null})
}

#[cfg(windows)]
pub fn installed() -> Value {
    json!({"codex":cli().is_some(),"t3":crate::t3::installed("t3").is_some(),
           "chrome":crate::t3::installed("chrome").is_some(),"edge":crate::t3::installed("edge").is_some(),
           "wechat":crate::t3::installed("wechat").is_some(),
           "editor":editor().and_then(|p|p.file_stem()?.to_str().map(String::from))})
}

#[cfg(unix)]
pub fn launch(_: &str, _: &Path) -> Result<Value, String> {
    Err("Use F8 to open apps on an island screen.".into())
}

#[cfg(windows)]
pub fn launch(app: &str, project: &Path) -> Result<Value, String> {
    let exe = match app {
        "t3" => t3().or_else(|| crate::t3::installed(app)),
        "editor" => editor(),
        _ => None,
    }
    .ok_or("This desktop app is not installed.")?;
    let mut command = Command::new(exe);
    if app == "editor" && project.is_absolute() && project.exists() {
        command.arg(project);
    }
    command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| e.to_string())?;
    Ok(json!({"launched":app}))
}

struct Session {
    child: Child,
    write: Option<ChildStdin>,
    read: mpsc::Receiver<Value>,
    reader: Option<thread::JoinHandle<()>>,
}
impl Session {
    fn new(exe: &Path, project: &Path) -> Result<Self, String> {
        let mut cmd = Command::new(exe);
        let mut child = hidden(&mut cmd)
            .args(["app-server", "--stdio"])
            .current_dir(project)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| e.to_string())?;
        let write = child.stdin.take();
        let out = child
            .stdout
            .take()
            .ok_or("Could not read Codex responses.")?;
        let (tx, read) = mpsc::channel();
        let reader = thread::spawn(move || {
            for line in BufReader::new(out).lines().map_while(Result::ok) {
                let Ok(value) = serde_json::from_str::<Value>(&line) else {
                    continue;
                };
                if tx.send(value).is_err() {
                    break;
                }
            }
        });
        Ok(Self {
            child,
            write,
            read,
            reader: Some(reader),
        })
    }
    fn initialize(&mut self) -> Result<(), String> {
        self.send(json!({"id":1,"method":"initialize","params":{
            "clientInfo":{"name":"gameos","title":"GameOS","version":"1.0.0"},
            "capabilities":{"experimentalApi":false,"requestAttestation":false}
        }}))
    }
    fn send(&mut self, msg: Value) -> Result<(), String> {
        let s = self.write.as_mut().ok_or("Codex has stopped.")?;
        writeln!(s, "{msg}")
            .and_then(|_| s.flush())
            .map_err(|e| e.to_string())
    }
}
impl Drop for Session {
    fn drop(&mut self) {
        self.write.take();
        for _ in 0..20 {
            if self.child.try_wait().ok().flatten().is_some() {
                break;
            }
            thread::sleep(Duration::from_millis(25))
        }
        let _ = self.child.kill();
        let _ = self.child.wait();
        if let Some(r) = self.reader.take() {
            let _ = r.join();
        }
    }
}

fn message(s: &str) -> String {
    s.chars().take(1600).collect()
}

pub fn run(ctx: &Context, root: &Path, project: &Path, args: &Value) -> Result<Value, String> {
    let prompt = args["prompt"].as_str().unwrap_or("").trim();
    if prompt.is_empty() || prompt.len() > 64000 {
        return Err("Enter a task of up to 64 KB.".into());
    }
    if !project.is_absolute() || !project.is_dir() {
        return Err("Select an existing project folder.".into());
    }
    let Some(exe) = cli() else {
        return Err("Install Codex CLI and sign in before starting a task.".into());
    };
    let edit = args["edit"].as_bool() == Some(true);
    let resume = args["thread"].as_str().filter(|id| !id.is_empty());
    let sandbox = if edit { "workspace-write" } else { "read-only" };
    ctx.progress(json!({"state":"Connecting","note":"Starting the local Codex app server"}));
    let mut api = Session::new(&exe, project)?;
    api.initialize()?;
    let input = context::input(root, args, prompt)?;
    let baseline = if edit {
        context::snapshot(ctx, project)
    } else {
        None
    };
    let fork = args["fork"].as_str().filter(|s| !s.is_empty());
    let selected = args["model"].as_str().filter(|m| !m.is_empty());
    let effort = args["effort"].as_str().filter(|s| !s.is_empty());
    let mut diff = String::new();
    let mut thread_id = String::new();
    let mut turn_id = String::new();
    let mut children = subagents::Subagents::default();
    let mut response = String::new();
    let mut model = String::new();
    let mut start = Instant::now();
    let mut stopping = None;
    let mut last_warning = String::new();
    let mut changed = vec![];
    let mut steer_id = 5;
    let inbox = ctx.inbox.as_deref();
    loop {
        if ctx.cancelled() {
            if thread_id.is_empty() || turn_id.is_empty() {
                return Err("Task cancelled.".into());
            }
            if let Some(s) = stopping {
                if Instant::now().duration_since(s) > Duration::from_secs(3) {
                    return Err("Task cancelled.".into());
                }
            } else {
                let _=api.send(json!({"id":4,"method":"turn/interrupt","params":{"threadId":thread_id,"turnId":turn_id}}));
                stopping = Some(Instant::now());
            }
        }
        if !ctx.cancelled()
            && let Some((packet, progress)) =
                inbox.and_then(|i| i.take(&thread_id, &turn_id, steer_id))
        {
            if packet["method"] == "turn/steer" {
                steer_id += 1;
            }
            api.send(packet)?;
            ctx.progress(progress);
        }
        if turn_id.is_empty() && start.elapsed() > Duration::from_secs(65) {
            return Err("Codex didn’t start a turn. Check sign-in and the chosen project.".into());
        }
        // Keep the app-server reader responsive while a person is replying.
        let interval = if inbox.is_some_and(Inbox::pending) {
            25
        } else {
            125
        };
        let msg = match api.read.recv_timeout(Duration::from_millis(interval)) {
            Ok(msg) => msg,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            Err(_) => return Err("The Codex process stopped before it could finish.".into()),
        };
        let method = msg["method"].as_str().unwrap_or_default();
        if !msg["id"].is_null() && !method.is_empty() {
            // Only permit actions already covered by the chosen sandbox. Never
            // elevate permissions on behalf of a web page or a background task.
            if method == "item/tool/requestUserInput" {
                let result = inbox
                    .filter(|_| !ctx.cancelled())
                    .ok_or("This turn cannot accept questions.")
                    .and_then(|i| i.request(&msg, &thread_id, &turn_id));
                match result {
                    Ok(Some(event)) => ctx.progress(event),
                    Ok(None) => (),
                    Err(reason) => {
                        api.send(json!({"id":msg["id"],"error":{"code":-32602,"message":reason}}))?
                    }
                }
            } else if matches!(
                method,
                "item/commandExecution/requestApproval" | "item/fileChange/requestApproval"
            ) {
                api.send(json!({"id":msg["id"],"result":{"decision":"decline"}}))?;
            } else {
                api.send(json!({"id":msg["id"],"error":{"code":-32601,"message":"Use the Codex client for this interaction."}}))?;
            }
            continue;
        }
        if let Some(id) = msg["id"].as_u64() {
            if (5..steer_id).contains(&id) {
                // A turn can finish as the user is typing. Never start a
                // replacement turn or forward potentially sensitive error text.
                if msg.get("error").is_some() {
                    ctx.progress(
                        json!({"state":"Working","note":"The turn did not accept that answer."}),
                    );
                }
                continue;
            }
            if let Some(e) = msg["error"]["message"].as_str() {
                return Err(message(e));
            }
            let result = &msg["result"];
            match id {
                1 => {
                    api.send(json!({"method":"initialized"}))?;
                    let mut settings =
                        json!({"cwd":project,"sandbox":sandbox,"approvalPolicy":"never"});
                    // The default Codex collaboration mode otherwise disables
                    // request_user_input. Scope this setting to this thread only.
                    if inbox.is_some() {
                        settings["config"] =
                            json!({"features.default_mode_request_user_input":true});
                    }
                    if let Some(m) = selected {
                        settings["model"] = json!(m);
                    }
                    let method = if let Some(t) = fork {
                        settings["threadId"] = json!(t);
                        "thread/fork"
                    } else if let Some(t) = resume {
                        settings["threadId"] = json!(t);
                        "thread/resume"
                    } else {
                        settings["ephemeral"] = json!(args["ephemeral"].as_bool().unwrap_or(false));
                        "thread/start"
                    };
                    api.send(json!({"id":2,"method":method,"params":settings}))?;
                }
                2 => {
                    thread_id = result["thread"]["id"]
                        .as_str()
                        .ok_or("Codex did not accept this project.")?
                        .into();
                    model = result["model"].as_str().unwrap_or("Codex").to_owned();
                    ctx.progress(
                        json!({"state":"Starting","thread":thread_id,"model":model,"note":sandbox}),
                    );
                    let mut params = json!({"threadId":thread_id,"input":input});
                    if let Some(m) = selected {
                        params["model"] = json!(m);
                    }
                    if let Some(level) = effort {
                        params["effort"] = json!(level);
                    }
                    api.send(json!({"id":3,"method":"turn/start","params":params}))?;
                    start = Instant::now();
                }
                3 => {
                    turn_id = result["turn"]["id"].as_str().unwrap_or_default().to_owned();
                    ctx.progress(json!({"state":"Working","note":"Task accepted"}));
                }
                _ => (),
            }
            continue;
        }
        let p = &msg["params"];
        // A child can report tools on this connection. Only its visual
        // activity crosses into the game, never its text or its requests.
        if !ctx.cancelled()
            && let Some(event) = children.observe(&thread_id, &turn_id, method, p)
        {
            ctx.progress(event);
        }
        if let Some(t) = p["threadId"].as_str()
            && t != thread_id
        {
            continue;
        }
        if !turn_id.is_empty()
            && p.get("turnId")
                .and_then(Value::as_str)
                .is_some_and(|id| id != turn_id)
        {
            continue;
        }
        match method {
            "serverRequest/resolved" if p["threadId"] == thread_id => {
                if let Some(progress) = inbox.and_then(|i| i.resolved(&p["requestId"])) {
                    ctx.progress(progress);
                }
            }
            "turn/diff/updated" => {
                if let Some(d) = p["diff"].as_str() {
                    diff = d.chars().take(131072).collect();
                    if diff.len() < d.len() {
                        diff.push_str("\n…\nOpen the project in your editor to review the rest of this change.")
                    }
                }
            }
            "turn/started" if turn_id.is_empty() => {
                turn_id = p["turn"]["id"].as_str().unwrap_or_default().to_owned()
            }
            "item/started" => {
                if let Some(event) = activity::started(&p["item"]) {
                    ctx.progress(event);
                }
            }
            "item/agentMessage/delta" => {
                if let Some(d) = p["delta"].as_str() {
                    ctx.progress(json!({"state":"Working","delta":d,"item":p["itemId"]}));
                }
            }
            "item/completed" => {
                let item = &p["item"];
                if let Some(event) = activity::completed(item) {
                    ctx.progress(event);
                }
                if !ctx.cancelled()
                    && !turn_id.is_empty()
                    && p["turnId"] == turn_id
                    && p["threadId"] == thread_id
                    && let Some(event) = inbox.and_then(|i| i.message(item))
                {
                    ctx.progress(event);
                }
                if item["type"] == "agentMessage"
                    && let Some(s) = item["text"].as_str()
                {
                    response = s.chars().take(120000).collect();
                    ctx.progress(json!({"state":"Working","response":response}));
                }
                if item["type"] == "fileChange"
                    && (item["status"].is_null() || item["status"] == "completed")
                    && let Some(changes) = item["changes"].as_array()
                {
                    for c in changes {
                        if let Some(path) = c["path"].as_str()
                            && changed.len() < 80
                        {
                            changed.push(path.to_owned())
                        }
                    }
                }
            }
            "error" => {
                last_warning = message(
                    p["error"]["message"]
                        .as_str()
                        .unwrap_or("The model returned an error."),
                );
                if p["willRetry"] == true {
                    ctx.progress(json!({"state":"Retrying","note":last_warning}));
                }
            }
            "turn/completed" => {
                let turn = &p["turn"];
                if !turn_id.is_empty() && turn["id"].as_str().is_some_and(|id| id != turn_id) {
                    continue;
                }
                if let Some(pending) = inbox.filter(|i| i.pending()) {
                    pending.clear();
                    ctx.progress(
                        json!({"state":"Working","note":"Question closed","question":null}),
                    );
                }
                if turn["status"] == "interrupted" {
                    return Err("Task cancelled.".into());
                }
                if turn["status"] != "completed" {
                    return Err(message(turn["error"]["message"].as_str().unwrap_or(
                        if last_warning.is_empty() {
                            "The Codex turn failed."
                        } else {
                            &last_warning
                        },
                    )));
                }
                context::changes(ctx, project, baseline, &mut changed);
                return Ok(
                    json!({"thread":thread_id,"response":response,"changed":changed,"diff":diff,"model":model,"state":"Done"}),
                );
            }
            _ => (),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    #[ignore = "Runs one real read-only Codex turn against generated data in a temporary directory"]
    fn live_codex() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(
            dir.path().join("sample.txt"),
            "The ferry leaves at LIME-5729.",
        )
        .unwrap();
        let ctx = Context::isolated();
        let result=run(&ctx,dir.path(),dir.path(),&json!({"ephemeral":true,"prompt":"This is an integration check in an empty temporary test folder. Read sample.txt in the current folder using a read-only tool. Return only the hyphenated ferry code. Do not edit anything or access anything outside this folder."})).unwrap();
        assert!(
            result["response"].as_str().unwrap().contains("LIME-5729"),
            "{}",
            result["response"]
        );
        println!("Real Codex task completed and read back the fixture.");
    }
}

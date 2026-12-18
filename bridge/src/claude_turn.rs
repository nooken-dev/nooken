//! One player-initiated turn in the installed Claude Code CLI. Keep credentials
//! and session storage in the CLI. Only send messages over the private pipe.
use crate::{codex::context, jobs::Context};
use base64::{Engine, engine::general_purpose::STANDARD};
use serde_json::{Map, Value, json};
use std::{
    collections::HashMap,
    fs::File,
    io::{BufRead, BufReader, BufWriter, Read, Write},
    path::Path,
    process::{Child, Command, Stdio},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};
use uuid::Uuid;

const STOPPED: &str = "Claude Code stopped before finishing. Check the CLI version and provider setup in this folder.";
const RESUME: &str =
    "Claude Code couldn't resume this chat. Check the folder and CLI profile, or start a new chat.";
const TEXT_LIMIT: usize = 120_000;

fn session_id(value: &Value) -> Option<&str> {
    value
        .as_str()
        .filter(|s| s.len() == 36 && Uuid::try_parse(s).is_ok())
}

fn accepted_session<'a>(args: &Value, value: &'a Value) -> Result<&'a str, String> {
    let id = session_id(value).ok_or(STOPPED)?;
    if let Some(source) = session_id(&args["fork"]) {
        if source == id {
            return Err(RESUME.into());
        }
    } else if session_id(&args["thread"]).is_some_and(|expected| expected != id) {
        return Err(RESUME.into());
    }
    Ok(id)
}

fn configure(cmd: &mut Command, project: &Path, args: &Value) -> Result<(), String> {
    // --tools limits built-ins only. Keep the player's MCP registry available
    // for discovery, but deny its tools in read-only mode. Ask rules take
    // precedence over saved allow rules without changing the CLI profile.
    let edit = args["edit"] == true;
    let tools = if edit {
        "Read,Glob,Grep,Skill,ToolSearch,AskUserQuestion,Edit,Write"
    } else {
        "Read,Glob,Grep,Skill,ToolSearch,AskUserQuestion"
    };
    let settings = json!({"permissions":{
        "blockReadsOutsideWorkingDirectories":true,
        "ask":["Edit","Write","mcp__*"]
    }});
    cmd.current_dir(project)
        .args([
            "-p",
            "--verbose",
            "--input-format",
            "stream-json",
            "--output-format",
            "stream-json",
            "--include-partial-messages",
            "--permission-mode",
            "default",
            "--permission-prompt-tool",
            "stdio",
            "--tools",
            tools,
            "--settings",
        ])
        .arg(settings.to_string());
    if !edit {
        cmd.args(["--disallowedTools", "mcp__*"]);
    }
    // --resume also accepts paths, names and URLs. Only a local session UUID
    // issued by Claude Code is a valid conversation handle here.
    let fork = !args["fork"].is_null() && args["fork"] != "";
    let id = if fork { &args["fork"] } else { &args["thread"] };
    if !id.is_null() && id != "" {
        cmd.args(["--resume", session_id(id).ok_or(RESUME)?]);
        if fork {
            cmd.arg("--fork-session");
        }
    } else if args["ephemeral"] == true {
        cmd.arg("--no-session-persistence");
    }
    Ok(())
}

fn input(root: &Path, args: &Value, prompt: &str) -> Result<Value, String> {
    // Use exactly the same managed-preview checks as Codex. Send embedded
    // images so Claude doesn't need filesystem access to the island save.
    let parts = context::input(root, args, prompt)?;
    let mut content = vec![json!({"type":"text","text":prompt})];
    for part in parts.as_array().into_iter().flatten().skip(1) {
        let error = "Couldn't open the selected picture.";
        let path = part["path"].as_str().ok_or(error)?;
        let mut bytes = Vec::new();
        let limit = 5 * 1024 * 1024;
        File::open(path)
            .and_then(|file| file.take(limit + 1).read_to_end(&mut bytes))
            .map_err(|_| error)?;
        if bytes.len() as u64 > limit {
            return Err("Choose a picture with a preview under 5 MB.".into());
        }
        content.push(json!({"type":"image","source":{
            "type":"base64","media_type":"image/png","data":STANDARD.encode(bytes)
        }}));
    }
    Ok(
        json!({"type":"user","session_id":"","parent_tool_use_id":null,
        "message":{"role":"user","content":content}}),
    )
}

struct Session {
    child: Child,
    write: Option<mpsc::Sender<Value>>,
    read: mpsc::Receiver<Value>,
}

impl Session {
    fn start(mut cmd: Command) -> Result<Self, String> {
        let mut child = cmd
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(
                |_| "Couldn't start Claude Code. Check the installation and project folder.",
            )?;
        let output = child.stdout.take().ok_or(STOPPED)?;
        let mut input = BufWriter::new(child.stdin.take().ok_or(STOPPED)?);
        // A CLI waiting on startup may not consume even one attached picture.
        // Don't block the cancellation loop on either end of the pipe.
        let (write, packets) = mpsc::channel::<Value>();
        thread::spawn(move || {
            for packet in packets {
                if serde_json::to_writer(&mut input, &packet).is_err()
                    || input.write_all(b"\n").and_then(|_| input.flush()).is_err()
                {
                    break;
                }
            }
        });
        let (events, read) = mpsc::sync_channel(32);
        thread::spawn(move || {
            let mut reader = BufReader::new(output);
            let mut line = Vec::new();
            loop {
                line.clear();
                let mut frame = reader.by_ref().take(16 * 1024 * 1024);
                if frame.read_until(b'\n', &mut line).is_err()
                    || line.is_empty()
                    || frame.limit() == 0
                {
                    break;
                }
                if let Ok(value) = serde_json::from_slice::<Value>(&line)
                    && events.send(value).is_err()
                {
                    break;
                }
            }
        });
        Ok(Self {
            child,
            write: Some(write),
            read,
        })
    }

    fn send(&self, packet: Value) -> Result<(), String> {
        self.write
            .as_ref()
            .ok_or(STOPPED)?
            .send(packet)
            .map_err(|_| STOPPED.into())
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        // EOF lets the CLI flush session history and stop its own transports.
        self.write.take();
        for _ in 0..40 {
            if self.child.try_wait().ok().flatten().is_some() {
                return;
            }
            thread::sleep(Duration::from_millis(25));
        }
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

fn label(value: &Value) -> Option<&str> {
    let s = value.as_str()?;
    (!s.is_empty()
        && s.len() <= 128
        && s.chars()
            .all(|c| c.is_alphanumeric() || " ._-:/()".contains(c))
        && !s.starts_with(['/', '.'])
        && !s.contains("://")
        && !s.contains(": "))
    .then_some(s)
}

fn names(list: &Value) -> Vec<&str> {
    list.as_array()
        .into_iter()
        .flatten()
        .filter_map(|v| label(v).or_else(|| label(&v["name"])))
        .filter(|s| !s.contains('/'))
        .take(128)
        .collect()
}

fn activity(block: &Value) -> Option<Value> {
    let (action, note) = match block["type"].as_str()? {
        "thinking" | "redacted_thinking" => ("think", "Working on the task"),
        "text" => ("reply", "Writing a reply"),
        "tool_use" => match block["name"].as_str()? {
            "Read" => ("read", "Reading a file"),
            "Grep" | "Glob" => ("search", "Finding files"),
            "Edit" | "Write" => ("edit", "Editing files"),
            "Skill" => ("tool", "Using a skill"),
            _ => ("tool", "Using a connected tool"),
        },
        _ => return None,
    };
    Some(json!({"state":"Working","activity":action,"note":note}))
}

// Never relay stderr or raw provider failures. They can contain credentials,
// request bodies, local paths or third-party diagnostic information.
fn failure(msg: &Value, resume: bool) -> &'static str {
    let code = msg["error"]
        .as_str()
        .or_else(|| msg["subtype"].as_str())
        .unwrap_or("");
    match code {
        "authentication_failed" | "oauth_token_revoked" | "unauthorized" => {
            "Claude Code couldn't sign in. Check the active provider or run claude in a terminal to sign in."
        }
        "billing_error" | "rate_limit" | "rate_limit_error" | "error_max_budget_usd" => {
            "The Claude Code provider reached its limit. Check your usage or try again later."
        }
        "invalid_request" | "invalid_request_error" => {
            "The provider rejected the request. Check the Claude Code model and any attached pictures."
        }
        "max_output_tokens" | "error_max_turns" => {
            "Claude Code reached the turn limit. Try a smaller task or continue in this chat."
        }
        "server_error" | "overloaded_error" => {
            "The Claude Code provider is unavailable. Check the connection or try again later."
        }
        _ if resume => RESUME,
        _ => STOPPED,
    }
}

fn control(id: &Value, reply: Value) -> Value {
    json!({"type":"control_response","response":{
        "subtype":"success","request_id":id,"response":reply
    }})
}

fn deny(id: &Value) -> Value {
    control(
        id,
        json!({"behavior":"deny","message":"Permission was not granted for this action."}),
    )
}

// Approval applies only to the displayed project-relative target. Reject
// traversal, hidden configuration files and symlinks out of the project.
fn edit_target(project: &Path, input: &Value) -> Option<String> {
    let path = project.join(input["file_path"].as_str()?);
    // On macOS the CLI may expand the working folder's /var or /tmp alias.
    let relative = path
        .strip_prefix(project)
        .ok()
        .or_else(|| path.strip_prefix(project.canonicalize().ok()?).ok())?;
    let mut current = project.to_path_buf();
    for part in relative.components() {
        let std::path::Component::Normal(name) = part else {
            return None;
        };
        if name.to_str()?.starts_with('.') {
            return None;
        }
        current.push(name);
        if current.is_symlink() {
            return None;
        }
    }
    let name = relative.to_str()?;
    (!name.is_empty()
        && name.len() <= 240
        && name
            .chars()
            .all(|c| c.is_alphanumeric() || " ._-/()".contains(c)))
    .then(|| name.to_owned())
}

enum Pending {
    Questions(Value),
    Approval {
        input: Value,
        target: Option<String>,
    },
}

impl Pending {
    fn new(project: &Path, edit: bool, request: &Value) -> Option<(Self, Value)> {
        let tool = request["tool_name"].as_str()?;
        let input = &request["input"];
        if request["subtype"] != "can_use_tool"
            || !input.is_object()
            || !request["agent_id"].is_null()
        {
            return None;
        }
        if tool == "AskUserQuestion" {
            let questions = &input["questions"];
            let rows = questions.as_array()?;
            if !(1..=8).contains(&rows.len()) {
                return None;
            }
            let mut presented = Vec::new();
            for (i, q) in rows.iter().enumerate() {
                if rows[..i]
                    .iter()
                    .any(|prev| prev["question"] == q["question"])
                {
                    return None;
                }
                let mut title = q["question"].as_str()?.to_owned();
                if q["multiSelect"] == true {
                    title.push_str(" For multiple choices, type the labels separated by commas.");
                }
                presented.push(json!({"id":format!("q{i}"),"header":q["header"],
                    "question":title,"options":q["options"],"isOther":true,
                    "isSecret":q.get("isSecret").unwrap_or(&Value::Bool(false))}));
            }
            return Some((Self::Questions(questions.clone()), Value::Array(presented)));
        }
        let mut target = None;
        let prompt = match tool {
            "Edit" | "Write" if edit => {
                let file = edit_target(project, input)?;
                let action = if tool == "Write" { "write" } else { "edit" };
                let prompt = format!("Allow Claude Code to {action} {file} in this project once?");
                target = Some(file);
                prompt
            }
            name if edit
                && name.starts_with("mcp__")
                && request["requires_user_interaction"] != true =>
            {
                let tool = label(&request["tool_name"])?;
                format!(
                    "Allow one call to {tool}? This connected tool can send data or make changes outside the project."
                )
            }
            "Skill" => format!(
                "Allow Claude Code to use the {} skill once?",
                label(&input["skill"])?
            ),
            _ => return None,
        };
        let rows = json!([{"id":"permission","question":prompt,"header":"Claude Code",
            "isOther":false,"options":[{"label":"Deny"},{"label":"Allow once"}]}]);
        Some((
            Self::Approval {
                input: input.clone(),
                target,
            },
            rows,
        ))
    }

    fn answer(self, project: &Path, packet: &Value) -> Value {
        let answers = &packet["result"]["answers"];
        let id = &packet["id"];
        let updated = match self {
            Self::Questions(questions) => {
                let mut replies = Map::new();
                for (i, q) in questions.as_array().into_iter().flatten().enumerate() {
                    let Some(text) = answers[format!("q{i}")]["answers"][0].as_str() else {
                        return deny(id);
                    };
                    replies.insert(
                        q["question"].as_str().unwrap_or_default().into(),
                        json!(text),
                    );
                }
                json!({"questions":questions,"answers":replies})
            }
            Self::Approval { input, target } => {
                if answers["permission"]["answers"][0] != "Allow once"
                    || (target.is_some() && edit_target(project, &input) != target)
                {
                    return deny(id);
                }
                input
            }
        };
        control(id, json!({"behavior":"allow","updatedInput":updated}))
    }
}

#[derive(Default)]
struct Turn {
    thread: String,
    model: String,
    response: String,
    item: u64,
    remaining: usize,
    pending: HashMap<String, Pending>,
}

impl Turn {
    fn request(&mut self, ctx: &Context, project: &Path, edit: bool, msg: &Value) -> Option<Value> {
        let id = &msg["request_id"];
        if msg["request"]["subtype"] != "can_use_tool" {
            return Some(json!({"type":"control_response","response":{
                "subtype":"error","request_id":id,"error":"Unsupported request."
            }}));
        }
        let Some(key) = id.as_str().filter(|s| !s.is_empty() && s.len() <= 256) else {
            return Some(deny(id));
        };
        let Some((pending, questions)) = Pending::new(project, edit, &msg["request"]) else {
            return Some(deny(id));
        };
        let Some(inbox) = ctx.inbox.as_deref().filter(|_| !ctx.cancelled()) else {
            return Some(deny(id));
        };
        let packet = json!({"id":id,"method":"item/tool/requestUserInput","params":{
            "threadId":self.thread,"turnId":"current","questions":questions
        }});
        let Ok(event) = inbox.request(&packet, &self.thread, "current") else {
            return Some(deny(id));
        };
        self.pending.insert(key.to_string(), pending);
        if let Some(event) = event {
            ctx.progress(event);
        }
        None
    }

    fn stream(&mut self, ctx: &Context, event: &Value) {
        match event["type"].as_str() {
            Some("message_start") => {
                self.item += 1;
                self.remaining = TEXT_LIMIT;
                self.response.clear();
            }
            Some("content_block_start") => {
                if let Some(step) = activity(&event["content_block"]) {
                    ctx.progress(step);
                }
            }
            Some("content_block_delta") if event["delta"]["type"] == "text_delta" => {
                if let Some(text) = event["delta"]["text"].as_str() {
                    let delta: String = text.chars().take(self.remaining).collect();
                    if !delta.is_empty() {
                        self.remaining -= delta.chars().count();
                        self.response.push_str(&delta);
                        ctx.progress(
                            json!({"state":"Working","item":self.item.to_string(),"delta":delta}),
                        );
                    }
                }
            }
            _ => (),
        }
    }

    fn assistant(&mut self, ctx: &Context, msg: &Value) {
        let mut text = String::new();
        for block in msg["message"]["content"].as_array().into_iter().flatten() {
            if block["type"] == "text" {
                if let Some(s) = block["text"].as_str() {
                    text.push_str(s);
                }
            } else if let Some(step) = activity(block) {
                ctx.progress(step);
            }
        }
        if !text.is_empty() {
            self.response = text.chars().take(TEXT_LIMIT).collect();
            ctx.progress(json!({"state":"Working","response":self.response}));
        }
    }
}

pub(crate) fn run(
    ctx: &Context,
    root: &Path,
    project: &Path,
    args: &Value,
) -> Result<Value, String> {
    let prompt = args["prompt"].as_str().unwrap_or("").trim();
    if prompt.is_empty() || prompt.len() > 64_000 {
        return Err("Enter a task of up to 64 KB.".into());
    }
    if !project.is_absolute() || !project.is_dir() {
        return Err("Select an existing project folder.".into());
    }
    ctx.progress(json!({"state":"Connecting","note":"Starting Claude Code"}));
    let message = input(root, args, prompt)?;
    execute(ctx, project, args, crate::claude::cli()?, message)
}

fn execute(
    ctx: &Context,
    project: &Path,
    args: &Value,
    mut cmd: Command,
    message: Value,
) -> Result<Value, String> {
    configure(&mut cmd, project, args)?;
    let edit = args["edit"] == true;
    let baseline = if edit {
        context::snapshot(ctx, project)
    } else {
        None
    };
    let continuing = session_id(&args["thread"]).is_some() || session_id(&args["fork"]).is_some();
    if ctx.cancelled() {
        return Err("Task cancelled.".into());
    }
    let cli = Session::start(cmd)?;
    cli.send(message)?;
    let start = Instant::now();
    let inbox = ctx.inbox.as_deref();
    let mut turn = Turn {
        model: "Claude Code".into(),
        remaining: TEXT_LIMIT,
        ..Turn::default()
    };
    loop {
        if ctx.cancelled() {
            let _ = cli.send(json!({"type":"control_request","request_id":"stop","request":{"subtype":"interrupt"}}));
            return Err("Task cancelled.".into());
        }
        if turn.thread.is_empty() && start.elapsed() > Duration::from_secs(65) {
            return Err(
                "Claude Code didn't start a turn. Check the CLI provider and selected folder."
                    .into(),
            );
        }
        if let Some((packet, progress)) = inbox.and_then(|i| i.take(&turn.thread, "current", 0))
            && let Some(id) = packet["id"].as_str()
            && let Some(pending) = turn.pending.remove(id)
            && !ctx.cancelled()
        {
            cli.send(pending.answer(project, &packet))?;
            ctx.progress(progress);
        }
        let interval = if inbox.is_some_and(|i| i.pending()) {
            25
        } else {
            125
        };
        let msg = match cli.read.recv_timeout(Duration::from_millis(interval)) {
            Ok(msg) => msg,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            Err(_) => return Err(if continuing { RESUME } else { STOPPED }.into()),
        };
        if ctx.cancelled() {
            continue;
        }
        let kind = msg["type"].as_str().unwrap_or_default();
        if !msg["parent_tool_use_id"].is_null()
            || (kind != "result"
                && !turn.thread.is_empty()
                && msg["session_id"]
                    .as_str()
                    .is_some_and(|id| id != turn.thread))
        {
            if kind == "control_request" {
                cli.send(deny(&msg["request_id"]))?;
            }
            continue;
        }
        match kind {
            "system" if msg["subtype"] == "init" => {
                let id = accepted_session(args, &msg["session_id"])?;
                turn.thread = id.to_owned();
                turn.model = label(&msg["model"]).unwrap_or("Claude Code").to_owned();
                ctx.progress(
                    json!({"state":"Working","activity":"think","note":"Task accepted",
                    "thread":turn.thread,"model":turn.model,
                    "mcp_servers":names(&msg["mcp_servers"]),"skills":names(&msg["skills"])}),
                );
            }
            "system" if msg["subtype"] == "api_retry" => {
                ctx.progress(
                    json!({"state":"Retrying","note":"Waiting for the Claude Code provider"}),
                );
            }
            "control_request" => {
                if let Some(reply) = turn.request(ctx, project, edit, &msg) {
                    cli.send(reply)?;
                }
            }
            "control_cancel_request" => {
                let id = &msg["request_id"];
                if let Some(key) = id.as_str() {
                    turn.pending.remove(key);
                }
                if let Some(event) = inbox.and_then(|i| i.resolved(id)) {
                    ctx.progress(event);
                }
            }
            "stream_event" => turn.stream(ctx, &msg["event"]),
            "assistant" if !msg["error"].is_null() => return Err(failure(&msg, false).into()),
            "assistant" => turn.assistant(ctx, &msg),
            "result" => {
                if msg["is_error"] == true || msg["subtype"] != "success" {
                    return Err(failure(&msg, continuing && turn.thread.is_empty()).into());
                }
                if turn.thread.is_empty() {
                    turn.thread = accepted_session(args, &msg["session_id"])?.into();
                } else if !msg["session_id"].is_null() && msg["session_id"] != turn.thread {
                    return Err(RESUME.into());
                }
                if let Some(result) = msg["result"].as_str().filter(|s| !s.is_empty()) {
                    turn.response = result.chars().take(TEXT_LIMIT).collect();
                }
                if let Some(inbox) = inbox.filter(|i| i.pending()) {
                    inbox.clear();
                    ctx.progress(
                        json!({"state":"Working","note":"Question closed","question":null}),
                    );
                }
                let mut changed = Vec::new();
                context::changes(ctx, project, baseline, &mut changed);
                return Ok(
                    json!({"state":"Done","thread":turn.thread,"model":turn.model,
                    "response":turn.response,"changed":changed,"diff":""}),
                );
            }
            _ => (),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ID: &str = "adface15-eec5-48f0-b6db-77c78419dd44";

    #[test]
    fn use_cli_profile_and_stdin_even_for_a_prompt_starting_with_flags() {
        let root = tempfile::tempdir().unwrap();
        let project = root.path();
        let args = json!({"thread":ID,"model":"other-provider","effort":"high","prompt":"--help\nprivate text"});
        let mut cmd = Command::new("claude");
        configure(&mut cmd, project, &args).unwrap();
        assert_eq!(cmd.get_current_dir(), Some(project));
        let argv: Vec<_> = cmd.get_args().map(|v| v.to_str().unwrap()).collect();
        assert!(argv.windows(2).any(|pair| pair == ["--resume", ID]));
        assert!(
            argv.windows(2)
                .any(|pair| pair == ["--disallowedTools", "mcp__*"])
        );
        let tools = argv.windows(2).find(|pair| pair[0] == "--tools").unwrap()[1];
        for name in ["Edit", "Write", "Bash"] {
            assert!(!tools.contains(name));
        }
        for flag in [
            "--model",
            "--effort",
            "--allowedTools",
            "--fork-session",
            "--help",
            "private text",
        ] {
            assert!(!argv.join(" ").contains(flag));
        }
        let packet = input(project, &args, args["prompt"].as_str().unwrap()).unwrap();
        assert_eq!(packet["message"]["content"][0]["text"], args["prompt"]);
        for invalid in [
            "--help",
            "../session",
            "https://example.org/session",
            "@latest",
        ] {
            assert!(
                configure(
                    &mut Command::new("claude"),
                    project,
                    &json!({"thread":invalid})
                )
                .is_err()
            );
        }
        let fork = json!({"fork":ID,"edit":true});
        let mut cmd = Command::new("claude");
        configure(&mut cmd, project, &fork).unwrap();
        assert!(cmd.get_args().any(|arg| arg == "--fork-session"));
        assert!(accepted_session(&fork, &json!(ID)).is_err());
        assert!(accepted_session(&fork, &json!(Uuid::new_v4().to_string())).is_ok());
    }

    #[test]
    fn only_assistant_text_and_safe_labels_reach_pip() {
        let mut turn = Turn::default();
        let ctx = Context::isolated();
        turn.stream(&ctx, &json!({"type":"message_start"}));
        for kind in ["thinking_delta", "input_json_delta", "text_delta"] {
            turn.stream(
                &ctx,
                &json!({"type":"content_block_delta","delta":{"type":kind,"text":kind}}),
            );
        }
        assert_eq!(turn.response, "text_delta");
        let read =
            json!({"type":"tool_use","name":"Read","input":{"file_path":"/private/credentials"}});
        let step = activity(&read).unwrap();
        assert_eq!(step["activity"], "read");
        assert!(!step.to_string().contains("private"));
        turn.assistant(&ctx,&json!({"message":{"content":[read,
            {"type":"thinking","text":"private"},{"type":"text","text":"Hello"},{"type":"text","text":"!"}]}}));
        assert_eq!(turn.response, "Hello!");
        let servers = json!([{"name":"local-tools","token":"private"},"/private/path","https://private",{"name":"line\nbreak"}]);
        assert_eq!(names(&servers), ["local-tools"]);
        let error = failure(
            &json!({"error":"authentication_failed","result":"private"}),
            false,
        );
        assert!(error.contains("sign in") && !error.contains("private"));
    }

    #[test]
    fn ask_user_replies_are_single_use_and_keyed_by_the_original_questions() {
        let project = Path::new(".");
        let question = json!({"question":"Ferry?","options":[{"label":"North"},{"label":"East"}]});
        let request = json!({"subtype":"can_use_tool","tool_name":"AskUserQuestion","input":{"questions":[question]}});
        let (pending, questions) = Pending::new(project, false, &request).unwrap();
        let inbox = crate::codex::Inbox::default();
        let packet = json!({"id":"private","method":"item/tool/requestUserInput",
            "params":{"threadId":ID,"turnId":"live","questions":questions}});
        let event = inbox.request(&packet, ID, "live").unwrap().unwrap();
        assert!(!event.to_string().contains("private"));
        let answer = json!({"request":event["question"]["request"],"answers":{"q0":"North"}});
        inbox.answer(&answer).unwrap();
        assert!(inbox.answer(&answer).is_err());
        let (packet, _) = inbox.take(ID, "live", 0).unwrap();
        let reply = pending.answer(project, &packet);
        assert_eq!(reply["response"]["request_id"], "private");
        assert_eq!(
            reply["response"]["response"]["updatedInput"],
            json!({
                "questions":[question],"answers":{"Ferry?":"North"}
            })
        );
    }

    #[test]
    fn edits_and_connected_tools_need_an_explicit_answer_and_never_change_saved_permissions() {
        let root = tempfile::tempdir().unwrap();
        let project = root.path();
        let mut request = json!({"subtype":"can_use_tool","tool_name":"Write","input":{"file_path":"hello.rs","content":"private"}});
        assert!(Pending::new(project, false, &request).is_none());
        for answer in ["yes", "Deny", "Allow once"] {
            let (pending, rows) = Pending::new(project, true, &request).unwrap();
            assert!(!rows.to_string().contains("private"));
            let packet =
                json!({"id":"one","result":{"answers":{"permission":{"answers":[answer]}}}});
            let reply = pending.answer(project, &packet);
            assert_eq!(
                reply["response"]["response"]["behavior"] == "allow",
                answer == "Allow once"
            );
            assert!(reply["response"]["response"]["updatedPermissions"].is_null());
        }
        for path in ["../sibling/file.rs", ".git/config", ".claude/settings.json"] {
            request["input"]["file_path"] = json!(path);
            assert!(Pending::new(project, true, &request).is_none());
        }
        request["tool_name"] = json!("Bash");
        assert!(Pending::new(project, true, &request).is_none());
        request["tool_name"] = json!("mcp__example__update");
        assert!(Pending::new(project, false, &request).is_none());
        assert!(Pending::new(project, true, &request).is_some());
        request["requires_user_interaction"] = json!(true);
        assert!(Pending::new(project, true, &request).is_none());
    }

    #[cfg(unix)]
    #[test]
    fn allow_a_project_alias_but_deny_a_link_swapped_in_before_approval() {
        let dir = tempfile::tempdir().unwrap();
        let project = dir.path().join("project");
        let alias = dir.path().join("alias");
        std::fs::create_dir(&project).unwrap();
        std::os::unix::fs::symlink(&project, &alias).unwrap();
        let target = project.canonicalize().unwrap().join("page.md");
        let request =
            json!({"subtype":"can_use_tool","tool_name":"Write","input":{"file_path":target}});
        let (pending, _) = Pending::new(&alias, true, &request).unwrap();
        std::os::unix::fs::symlink(dir.path().join("elsewhere.md"), &target).unwrap();
        let reply = pending.answer(
            &alias,
            &json!({"id":"one","result":{"answers":{"permission":{"answers":["Allow once"]}}}}),
        );
        assert_eq!(reply["response"]["response"]["behavior"], "deny");
    }

    #[cfg(unix)]
    #[test]
    fn simulated_cli_reads_a_message_answers_a_denied_tool_and_finishes() {
        let dir = tempfile::tempdir().unwrap();
        let mut cmd = Command::new("/bin/sh");
        cmd.arg("-c").arg(r#"
            IFS= read -r packet || exit 1
            case "$packet" in *fixture*) ;; *) exit 2;; esac
            echo '{"type":"system","subtype":"init","model":"mimo-test","session_id":"adface15-eec5-48f0-b6db-77c78419dd44"}'
            echo '{"type":"control_request","request_id":"a","request":{"subtype":"can_use_tool","tool_name":"Write","input":{"file_path":"test.txt"}}}'
            IFS= read -r reply || exit 3
            case "$reply" in *'"behavior":"deny"'*) ;; *) exit 4;; esac
            echo '{"type":"assistant","message":{"content":[{"type":"text","text":"done"}]}}'
            echo '{"type":"assistant","parent_tool_use_id":"child","message":{"content":[{"type":"text","text":"private"}]}}'
            echo '{"type":"result","subtype":"success","is_error":false}'
        "#);
        let body = input(dir.path(), &json!({}), "fixture").unwrap();
        let result = execute(&Context::isolated(), dir.path(), &json!({}), cmd, body).unwrap();
        assert_eq!(
            result,
            json!({"thread":ID,"model":"mimo-test","state":"Done","response":"done","changed":[],"diff":""})
        );
    }
}

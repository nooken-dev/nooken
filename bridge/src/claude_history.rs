//! Read-only access to Claude Code's local project transcripts. Only session
//! metadata and visible conversation text cross the bridge.
use rustix::fs::{Dir, Mode, OFlags, open, openat};
use serde::Serialize;
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet},
    fs::File,
    io,
    os::{
        fd::OwnedFd,
        unix::fs::{FileExt, MetadataExt},
    },
    path::{Component, Path, PathBuf},
    time::UNIX_EPOCH,
};
use uuid::Uuid;

const PREVIEW: u64 = 64 * 1024;
const HISTORY: u64 = 16 * 1024 * 1024;
const MAX_TEXT: usize = 1024 * 1024;
const MAX_MESSAGES: usize = 512;

#[derive(Serialize)]
struct Session {
    thread: String,
    title: String,
    folder: PathBuf,
    last: u64,
}

#[derive(Default, Serialize)]
struct Turn {
    prompt: String,
    response: String,
}

fn valid_thread(thread: &str) -> bool {
    thread.len() == 36 && Uuid::try_parse(thread).is_ok()
}

// Pin both directory levels before opening any files. Directory entries can
// change during a scan, so checking symlink_metadata beforehand isn't enough.
fn projects(config: &Path, mut visit: impl FnMut(&OwnedFd)) -> Result<(), String> {
    let flags = OFlags::RDONLY | OFlags::DIRECTORY | OFlags::CLOEXEC | OFlags::NOFOLLOW;
    let error = "Could not open Claude Code's project history.";
    let root = match open(config.join("projects"), flags, Mode::empty()) {
        Ok(fd) => fd,
        Err(rustix::io::Errno::NOENT) => return Ok(()),
        Err(_) => return Err(error.into()),
    };
    for item in Dir::read_from(&root).map_err(|_| error)? {
        let item = item.map_err(|_| error)?;
        let name = item.file_name();
        if !matches!(name.to_bytes(), b"." | b"..")
            && let Ok(dir) = openat(&root, name, flags, Mode::empty())
        {
            visit(&dir);
        }
    }
    Ok(())
}

pub(crate) fn list(config: &Path) -> Result<Value, String> {
    let mut sessions = Vec::new();
    projects(config, |dir| {
        let Ok(entries) = Dir::read_from(dir) else {
            return;
        };
        for entry in entries.flatten() {
            if let Ok(name) = entry.file_name().to_str()
                && let Some(thread) = name.strip_suffix(".jsonl")
                && valid_thread(thread)
                && let Some((session, _, _)) = inspect(dir, thread)
            {
                sessions.push(session);
            }
        }
    })?;
    sessions.sort_by(|a, b| b.last.cmp(&a.last).then_with(|| a.thread.cmp(&b.thread)));
    let mut seen = HashSet::new();
    sessions.retain(|s| seen.insert(s.thread.clone()));
    Ok(json!({"sessions": sessions}))
}

// Look up just this UUID in each project. No caller-supplied path or stored
// UI selection determines where a resumed Claude process will run.
fn find(config: &Path, thread: &str) -> Result<(Session, File, u64), String> {
    if !valid_thread(thread) {
        return Err("Invalid Claude Code session.".into());
    }
    let mut selected: Option<(Session, File, u64)> = None;
    projects(config, |dir| {
        if let Some(found) = inspect(dir, thread)
            && selected
                .as_ref()
                .is_none_or(|old| old.0.last < found.0.last)
        {
            selected = Some(found);
        }
    })?;
    selected.ok_or_else(|| "This Claude Code session is no longer available.".into())
}

pub(crate) fn folder(config: &Path, thread: &str) -> Result<PathBuf, String> {
    let path = find(config, thread)?.0.folder;
    if !path.is_absolute() || !path.is_dir() {
        return Err("Restore this chat's project folder before resuming it.".into());
    }
    Ok(path)
}

fn inspect(dir: &OwnedFd, thread: &str) -> Option<(Session, File, u64)> {
    let flags = OFlags::RDONLY | OFlags::CLOEXEC | OFlags::NOFOLLOW | OFlags::NONBLOCK;
    let fd = openat(dir, format!("{thread}.jsonl"), flags, Mode::empty()).ok()?;
    let file = File::from(fd);
    let stat = file.metadata().ok()?;
    if !stat.is_file() || stat.nlink() != 1 || stat.len() == 0 {
        return None;
    }
    let len = stat.len();
    let last = stat
        .modified()
        .ok()?
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let mut preview = sample(&file, len, PREVIEW).ok()?;
    let mut info = describe(&preview);
    // A large first prompt (e.g. with an image) can fill the whole preview.
    if len > 2 * PREVIEW
        && info
            .as_ref()
            .is_none_or(|(_, path)| path.as_os_str().is_empty())
    {
        preview = sample(&file, len, MAX_TEXT as u64).ok()?;
        info = describe(&preview);
    }
    let (title, folder) = info?;
    Some((
        Session {
            thread: thread.into(),
            title,
            folder,
            last,
        },
        file,
        len,
    ))
}

// For larger files sample complete JSONL records from the beginning and end.
// Never parse a fragment of a tool payload as a top-level record.
fn sample(file: &File, len: u64, limit: u64) -> io::Result<Vec<u8>> {
    let mut bytes = vec![0; len.min(2 * limit) as usize];
    if len <= 2 * limit {
        file.read_exact_at(&mut bytes, 0)?;
    } else {
        let (head, tail) = bytes.split_at_mut(limit as usize);
        file.read_exact_at(head, 0)?;
        file.read_exact_at(tail, len - limit)?;
        let end = head.iter().rposition(|&b| b == b'\n').map_or(0, |i| i + 1);
        let start = tail
            .iter()
            .position(|&b| b == b'\n')
            .map_or(tail.len(), |i| i + 1);
        bytes.drain(end..limit as usize + start);
    }
    Ok(bytes)
}

fn describe(bytes: &[u8]) -> Option<(String, PathBuf)> {
    let mut path = None;
    let mut title = None;
    let mut rank = 0;
    for line in bytes.split(|&b| b == b'\n') {
        let Ok(row) = serde_json::from_slice::<Value>(line) else {
            continue;
        };
        if row["isSidechain"] == true || row["teamName"].is_string() {
            continue;
        }
        let kind = row["type"].as_str().unwrap_or_default();
        let cwd = if kind == "relocated" {
            row["relocatedCwd"].as_str()
        } else if path.is_none() {
            row["cwd"].as_str()
        } else {
            None
        };
        if let Some(cwd) = cwd {
            // The first working directory belongs to the project. Later ones
            // can reflect a tool changing directories. Only /cd relocates it.
            let safe = cwd.len() <= 4096
                && !cwd.chars().any(char::is_control)
                && Path::new(cwd).is_absolute()
                && !Path::new(cwd)
                    .components()
                    .any(|c| c == Component::ParentDir);
            path = Some(if safe {
                PathBuf::from(cwd)
            } else {
                PathBuf::new()
            });
        }
        let prompt;
        let (priority, candidate) = match kind {
            "custom-title" => (5, row["customTitle"].as_str()),
            "ai-title" => (4, row["aiTitle"].as_str()),
            "last-prompt" => (3, row["lastPrompt"].as_str()),
            "summary" => (2, row["summary"].as_str()),
            "user" if rank == 0 => {
                prompt = visible_text(&row, "user");
                (1, prompt.as_deref())
            }
            "assistant" if title.is_none() && visible_text(&row, kind).is_some() => {
                (0, Some("Claude Code chat"))
            }
            _ => continue,
        };
        if priority >= rank
            && let Some(candidate) = candidate.filter(|s| !synthetic(s))
        {
            let short: String = candidate.trim().chars().take(120).collect();
            title = Some(short.split_whitespace().collect::<Vec<_>>().join(" "));
            rank = priority;
        }
    }
    Some((title?, path.unwrap_or_default()))
}

fn synthetic(text: &str) -> bool {
    let text = text.trim_start();
    text.is_empty()
        || [
            "<local-command-",
            "<command-name>",
            "<command-message>",
            "<bash-input>",
            "<bash-stdout>",
            "<bash-stderr>",
            "<system-reminder>",
            "<session-start-hook>",
            "<task-notification>",
            "<teammate-message",
            "<ide_opened_file>",
            "<ide_selection>",
            "<tick>",
            "<goal>",
            "[Request interrupted by user",
        ]
        .iter()
        .any(|prefix| text.starts_with(prefix))
}

fn visible_text(row: &Value, kind: &str) -> Option<String> {
    if !matches!(kind, "user" | "assistant")
        || row["isMeta"] == true
        || row["isCompactSummary"] == true
        || row["isSidechain"] == true
        || row["teamName"].is_string()
        || row["isApiErrorMessage"] == true
        || !row["toolUseResult"].is_null()
        || row["message"]["role"]
            .as_str()
            .is_some_and(|role| role != kind)
    {
        return None;
    }
    let visible = |s: &str| !s.trim().is_empty() && (kind != "user" || !synthetic(s));
    let text = match &row["message"]["content"] {
        Value::String(s) if visible(s) => s.clone(),
        Value::Array(parts) => {
            if kind == "user" && parts.iter().any(|part| part["type"] == "tool_result") {
                return None;
            }
            let text = parts
                .iter()
                .filter(|part| part["type"] == "text")
                .filter_map(|part| part["text"].as_str())
                .filter(|text| visible(text))
                .collect::<Vec<_>>()
                .join("\n");
            if text.is_empty()
                && kind == "user"
                && parts
                    .iter()
                    .any(|part| part["type"] == "image" || part["type"] == "document")
            {
                return Some("[Attachment]".into());
            }
            text
        }
        _ => return None,
    };
    (!text.is_empty()).then_some(text)
}

pub(crate) fn read(config: &Path, thread: &str) -> Result<Value, String> {
    let (session, file, len) = find(config, thread)?;
    let start = len.saturating_sub(HISTORY + 1);
    let mut bytes = vec![0; (len - start) as usize];
    file.read_exact_at(&mut bytes, start)
        .map_err(|_| "Could not read this Claude Code session.")?;
    let mut truncated = start > 0;
    let mut lines = bytes.split(|&b| b == b'\n');
    if truncated {
        lines.next();
    }

    // A rewind can leave abandoned turns in the file. Remember the latest
    // visible ancestor of each ID, including links through hidden tool events.
    let mut ancestors = HashMap::new();
    let mut chain = Vec::new();
    for line in lines {
        if line.len() > MAX_TEXT {
            truncated = true;
            continue;
        }
        let Ok(row) = serde_json::from_slice::<Value>(line) else {
            continue;
        };
        let Some(kind @ ("user" | "assistant" | "system" | "attachment" | "progress")) =
            row["type"].as_str()
        else {
            continue;
        };
        let mut parent = row["parentUuid"]
            .as_str()
            .and_then(|id| ancestors.get(id).copied())
            .unwrap_or_else(|| chain.len().checked_sub(1));
        if let Some(text) = visible_text(&row, kind) {
            chain.push((parent, kind == "user", text));
            parent = Some(chain.len() - 1);
        }
        if let Some(id) = row["uuid"].as_str() {
            ancestors.insert(id.to_owned(), parent);
        }
    }
    let mut turns = Vec::new();
    let mut budget = MAX_TEXT;
    let mut next = chain.len().checked_sub(1);
    while let Some(index) = next {
        let (parent, user, text) = &chain[index];
        if turns.len() >= MAX_MESSAGES || text.len() > budget {
            truncated = true;
            break;
        }
        budget -= text.len();
        turns.push((*user, text));
        next = *parent;
    }
    let mut messages = Vec::new();
    for (user, text) in turns.into_iter().rev() {
        if user || messages.is_empty() {
            messages.push(Turn::default());
        }
        let turn = messages.last_mut().unwrap();
        if user {
            turn.prompt.push_str(text);
        } else {
            if !turn.response.is_empty() {
                turn.response.push_str("\n\n");
            }
            turn.response.push_str(text);
        }
    }
    let mut result = json!(session);
    result["messages"] = json!(messages);
    result["truncated"] = json!(truncated);
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        fs,
        io::{Seek, SeekFrom, Write},
        os::unix::fs::symlink,
        time::Duration,
    };

    const A: &str = "8a497bdc-98a1-4b7c-93c3-81073d914cb7";
    const B: &str = "a39f0b42-649e-43cd-98a5-a9038d3214c4";

    fn transcript(root: &Path, project: &str, id: &str, rows: &[Value]) -> File {
        let dir = root.join("projects").join(project);
        fs::create_dir_all(&dir).unwrap();
        let mut file = File::create(dir.join(format!("{id}.jsonl"))).unwrap();
        for row in rows {
            writeln!(file, "{row}").unwrap();
        }
        file
    }

    #[test]
    fn lists_projects_newest_first_and_resumes_only_in_the_saved_location() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        assert_eq!(list(root).unwrap(), json!({"sessions":[]}));
        let gone = root.join("missing");
        transcript(
            root,
            "one",
            A,
            &[
                json!({"type":"user","cwd":gone,"message":{"content":"Original\n   chat 👋"}}),
                json!({"type":"assistant","cwd":root,"message":{"content":"Hello"}}),
            ],
        )
        .set_modified(UNIX_EPOCH + Duration::from_secs(1_700_000_000))
        .unwrap();
        transcript(
            root,
            "two",
            B,
            &[
                json!({"type":"user","cwd":gone,"message":{"content":"New project"}}),
                json!({"type":"relocated","relocatedCwd":root}),
                json!({"type":"custom-title","customTitle":"First name"}),
                json!({"type":"custom-title","customTitle":"Renamed"}),
                json!({"type":"ai-title","aiTitle":"Generated name"}),
            ],
        )
        .set_modified(UNIX_EPOCH + Duration::from_secs(1_700_000_100))
        .unwrap();
        assert_eq!(
            list(root).unwrap(),
            json!({"sessions":[
                {"thread":B,"title":"Renamed","folder":root,"last":1_700_000_100},
                {"thread":A,"title":"Original chat 👋","folder":gone,"last":1_700_000_000}
            ]})
        );
        assert_eq!(folder(root, B).unwrap(), root);
        assert!(folder(root, A).is_err());
        assert_eq!(read(root, A).unwrap()["messages"][0]["response"], "Hello");
    }

    #[test]
    fn reconstructs_visible_turns_and_ignores_pending_or_private_records() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut file = transcript(
            root,
            "project",
            A,
            &[
                json!({"type":"user","isMeta":true,"message":{"content":"private"}}),
                json!({"type":"user","message":{"content":"<local-command-stdout>private"}}),
                json!({"type":"user","cwd":root,"uuid":"start","message":{"role":"user","content":[
                    {"type":"image","source":{"data":"private"}},{"type":"text","text":"Question"}
                ]}}),
                json!({"type":"assistant","parentUuid":"start","message":{"content":"Abandoned"}}),
                json!({"type":"assistant","parentUuid":"start","uuid":"call","message":{"content":[
                    {"type":"thinking","thinking":"private"},{"type":"text","text":"Checking"},
                    {"type":"tool_use","input":{"customTitle":"private","cwd":"/private"}}
                ]}}),
                json!({"type":"user","parentUuid":"call","uuid":"result","message":{"content":[
                    {"type":"tool_result","content":[{"type":"text","text":"private"}]}
                ]}}),
                json!({"type":"assistant","parentUuid":"result","message":{"content":"Answer"}}),
                json!({"type":"user","isSidechain":true,"message":{"content":"private"}}),
                json!({"type":"user","isCompactSummary":true,"message":{"content":"private"}}),
                json!({"type":"user","message":{"content":"Next"}}),
            ],
        );
        file.write_all(b"bad record\n{\"type\":\"assistant\"")
            .unwrap();
        let chat = read(root, A).unwrap();
        assert_eq!(chat["title"], "Question");
        assert_eq!(
            chat["messages"],
            json!([
                {"prompt":"Question","response":"Checking\n\nAnswer"},
                {"prompt":"Next","response":""}
            ])
        );
        assert_eq!(chat["truncated"], false);
        assert!(!chat.to_string().contains("private"));
    }

    #[test]
    fn skips_links_subagents_other_files_and_invalid_ids() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let row = json!({"type":"user","cwd":root,"message":{"content":"private"}});
        transcript(root, "one", "agent-42", std::slice::from_ref(&row));
        transcript(root, "one/subagents", A, std::slice::from_ref(&row));
        let external = root.join("outside");
        transcript(&external, "two", A, std::slice::from_ref(&row));
        transcript(&external, "two", B, &[row]);
        let project = external.join("projects/two");
        symlink(&project, root.join("projects/link")).unwrap();
        symlink(
            project.join(format!("{B}.jsonl")),
            root.join(format!("projects/one/{B}.jsonl")),
        )
        .unwrap();
        fs::hard_link(
            project.join(format!("{A}.jsonl")),
            root.join(format!("projects/one/{A}.jsonl")),
        )
        .unwrap();
        assert_eq!(list(root).unwrap(), json!({"sessions":[]}));
        for id in [A, B, "agent-42", "../outside", "--resume", ""] {
            assert!(read(root, id).is_err());
            assert!(folder(root, id).is_err());
        }
    }

    #[test]
    fn keeps_attachment_only_chats_without_exposing_payloads_or_trusting_traversal() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        transcript(
            root,
            "project",
            A,
            &[
                json!({"type":"user","cwd":root,"message":{"content":[
                    {"type":"image","source":{"data":"private"}}
                ]}}),
                json!({"type":"relocated","relocatedCwd":root.join("..")}),
                json!({"type":"assistant","cwd":root,"message":{"content":"OK"}}),
            ],
        );
        let chat = read(root, A).unwrap();
        assert_eq!(
            chat["messages"],
            json!([{"prompt":"[Attachment]","response":"OK"}])
        );
        assert_eq!(chat["folder"], "");
        assert!(!chat.to_string().contains("private"));
        assert!(folder(root, A).is_err());
    }

    #[test]
    fn samples_large_files_and_returns_recent_complete_turns() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut file = transcript(
            root,
            "project",
            A,
            &[json!({"type":"user","cwd":root,"message":{"content":"First prompt"}})],
        );
        file.seek(SeekFrom::Start(HISTORY + PREVIEW)).unwrap();
        writeln!(
            file,
            "\n{}",
            json!({"type":"user","message":{"content":"Latest"}})
        )
        .unwrap();
        writeln!(
            file,
            "{}",
            json!({"type":"ai-title","aiTitle":"Tail title"})
        )
        .unwrap();
        let chat = read(root, A).unwrap();
        assert_eq!(chat["title"], "Tail title");
        assert_eq!(chat["folder"], json!(root));
        assert_eq!(chat["messages"], json!([{"prompt":"Latest","response":""}]));
        assert_eq!(chat["truncated"], true);
    }
}

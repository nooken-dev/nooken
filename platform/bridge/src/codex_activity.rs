//! Translate the app-server's structured tools to small, transient world
//! events. Never include commands, arguments, outputs, patches or search terms.
use crate::files::{self as island_files, FileKind};
use serde_json::{Value, json};
use std::collections::HashSet;

/// Returns a displayable filename for an island activity event.
fn leaf(path: &str) -> Option<&str> {
    let name = path.rsplit(['/', '\\']).next()?;
    if name.is_empty()
        || name.starts_with('.')
        || name.chars().count() > 80
        || !name
            .chars()
            .all(|character| character.is_alphanumeric() || " ._-()".contains(character))
    {
        return None;
    }
    let lower = name.to_ascii_lowercase();
    if [
        "credential",
        "secret",
        "password",
        "token",
        "private",
        "auth.",
        "id_rsa",
        "id_ed25519",
        "keychain",
        "apikey",
        "api_key",
    ]
    .iter()
    .any(|part| lower.contains(part))
        || (!island_files::text_file(name)
            && !matches!(
                island_files::classify(name),
                FileKind::Photo | FileKind::Pdf | FileKind::Sheet | FileKind::Model | FileKind::Paper | FileKind::Disc | FileKind::Tape
            ))
    {
        return None;
    }
    Some(name)
}

fn step(kind: &str, note: &str) -> Value {
    json!({"state":"Working","activity":kind,"note":note})
}

fn files(mut data: Value, path: &Value, count: usize) -> Value {
    if let Some(name) = path.as_str().and_then(leaf) {
        data["file"] = json!(name);
    }
    if count > 0 {
        data["count"] = json!(count.min(10000));
    }
    data
}

// A compound command may have more than one action. Prefer an explicit
// file read over the listing which located it, without interpreting shell text.
fn command(item: &Value) -> Value {
    let mut searching = false;
    let mut first = None;
    let mut paths = HashSet::new();
    for action in item["commandActions"].as_array().into_iter().flatten() {
        match action["type"].as_str() {
            Some("read") => {
                let path = action
                    .get("path")
                    .filter(|p| p.is_string())
                    .unwrap_or(&action["name"]);
                first.get_or_insert(path);
                if let Some(path) = path.as_str() {
                    paths.insert(path);
                    if paths.len() == 10000 {
                        break;
                    }
                }
            }
            Some("search" | "listFiles") => searching = true,
            _ => (),
        }
    }
    if let Some(path) = first {
        let note = if paths.len() > 1 {
            "Reading files"
        } else {
            "Reading a file"
        };
        files(step("read", note), path, paths.len().max(1))
    } else if searching {
        step("search", "Finding files")
    } else {
        step("command", "Running a command")
    }
}

fn edit(item: &Value) -> Value {
    let count = item["changes"].as_array().map_or(0, Vec::len);
    files(
        step("edit", "Editing files"),
        &item["changes"][0]["path"],
        count,
    )
}

pub(super) fn started(item: &Value) -> Option<Value> {
    Some(match item["type"].as_str()? {
        "agentMessage" => step("reply", "Writing a reply"),
        "commandExecution" => command(item),
        "fileChange" => edit(item),
        "imageView" => files(step("read", "Viewing a picture"), &item["path"], 1),
        "webSearch" => step("web", "Searching the web"),
        "mcpToolCall" if island_tool(item) == Some("puffin_read_source") => {
            let mut data = step("read", "Reading a file");
            if let Some(id) = handle(&item["arguments"]["source"]) {
                data["source"] = json!(id);
            }
            data
        }
        "mcpToolCall" | "dynamicToolCall" | "collabAgentToolCall" | "imageGeneration" => {
            step("tool", "Using a connected tool")
        }
        "reasoning" => step("think", "Working on the task"),
        "plan" => step("plan", "Planning"),
        _ => return None,
    })
}

fn island_tool(item: &Value) -> Option<&str> {
    match item["server"].as_str()? {
        "puffin-bay" | "puffin_bay" => item["tool"].as_str(),
        _ => None,
    }
}

fn handle(value: &Value) -> Option<&str> {
    value
        .as_str()
        .filter(|s| s.len() == 24 && s.bytes().all(|b| b.is_ascii_hexdigit()))
}

// Only a newly opened browser has a surface we can associate with this
// operation. Never forward a URL or the rest of the MCP response to the HUD.
fn browser(item: &Value) -> Option<Value> {
    if island_tool(item)? != "puffin_open_app" || item["arguments"]["new_window"] != true {
        return None;
    }
    let line = &item["result"]["content"][0];
    let text = line["text"].as_str()?;
    if line["type"] != "text" || text.len() > 4096 {
        return None;
    }
    let opened: Value = serde_json::from_str(text).ok()?;
    if !matches!(opened["app"].as_str(), Some("chrome" | "firefox")) {
        return None;
    }
    let mut data = step("web", "Using the browser");
    data["browser"] = json!(handle(&opened["id"])?);
    Some(data)
}

pub(super) fn completed(item: &Value) -> Option<Value> {
    if item["status"] != "completed" {
        return None;
    }
    let (mut data, note) = match item["type"].as_str()? {
        "mcpToolCall" => return browser(item),
        "fileChange" if item["changes"].as_array().is_some_and(|c| !c.is_empty()) => {
            (edit(item), "Updated files")
        }
        "commandExecution" if item["exitCode"].as_i64() == Some(0) => {
            let result = command(item);
            let note = match result["activity"].as_str()? {
                "search"
                    if item["aggregatedOutput"]
                        .as_str()
                        .is_some_and(|s| !s.trim().is_empty()) =>
                {
                    "Found matches"
                }
                "read" if result["count"].as_u64().unwrap_or(0) > 1 => "Read files",
                "read" => "Read a file",
                _ => return None,
            };
            (result, note)
        }
        _ => return None,
    };
    data["activity"] = json!("carry");
    data["note"] = json!(note);
    Some(data)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_forward_specific_island_handles() {
        let id = "abcdef0123456789abcdef01";
        let result = json!({"id":id,"app":"firefox","title":"hidden title"}).to_string();
        let mut call = json!({"type":"mcpToolCall","server":"puffin-bay","tool":"puffin_open_app",
            "status":"completed","result":{"content":[{"type":"text","text":result}]},
            "arguments":{"new_window":true,"url":"hidden address"}});
        let event = completed(&call).unwrap();
        assert_eq!(event["browser"], id);
        assert!(!event.to_string().contains("hidden"));
        call["server"] = json!("other");
        assert!(completed(&call).is_none());
        call["server"] = json!("puffin-bay");
        call["arguments"]["new_window"] = json!(false);
        assert!(completed(&call).is_none());
        call["tool"] = json!("puffin_read_source");
        call["arguments"] = json!({"source":id});
        assert_eq!(started(&call).unwrap()["source"], id);
        call["arguments"]["source"] = json!("hidden path");
        assert!(started(&call).unwrap().get("source").is_none());
    }

    #[test]
    fn classify_structured_tools_without_exposing_raw_strings() {
        let mut item = json!({
            "type":"commandExecution","id":"tool",
            "command":"/bin/bash -lc 'echo hidden-command'",
            "aggregatedOutput":"some hidden-result text",
            "status":"completed", "exitCode":0
        });
        for (action, expected) in [
            ("listFiles", "search"),
            ("search", "search"),
            ("read", "read"),
            ("unknown", "command"),
        ] {
            item["commandActions"] =
                json!([{"type":action,"path":"/hidden-directory/wharf.rs","query":"hidden-query"}]);
            let active = started(&item).unwrap();
            assert_eq!(active["activity"], expected);
            assert!(!active.to_string().contains("hidden"));
            if expected == "read" {
                assert_eq!(active["file"], "wharf.rs");
            } else {
                assert!(active["file"].is_null());
            }
            if expected != "command" {
                let result = completed(&item).unwrap();
                assert_eq!(result["activity"], "carry");
                assert!(!result.to_string().contains("hidden"));
            }
        }
        for (name, kind) in [
            ("agentMessage", "reply"),
            ("webSearch", "web"),
            ("plan", "plan"),
            ("mcpToolCall", "tool"),
            ("dynamicToolCall", "tool"),
            ("reasoning", "think"),
        ] {
            let step = started(&json!({"type":name,"text":"hidden"})).unwrap();
            assert_eq!(step["activity"], kind);
            assert!(!step.to_string().contains("hidden"));
        }
        assert!(started(&json!({"type":"userMessage","text":"Run ls"})).is_none());
    }

    #[test]
    fn one_command_can_read_a_stack_without_counting_the_same_file_twice() {
        let item = json!({"type":"commandExecution","status":"completed","exitCode":0,
            "commandActions":[{"type":"listFiles"},
              {"type":"read","path":"project/guide.md"},
              {"type":"read","path":"project/about.md"},
              {"type":"read","path":"project/guide.md"}]});
        for seen in [started(&item).unwrap(), completed(&item).unwrap()] {
            assert_eq!(seen["file"], "guide.md");
            assert_eq!(seen["count"], 2);
            assert!(!seen.to_string().contains("project/"));
        }
    }

    #[test]
    fn only_confirmed_results_become_carries() {
        let mut item = json!({"type":"commandExecution","commandActions":[{"type":"search"}],"status":"completed","exitCode":0,"aggregatedOutput":"  "});
        let is_carry = |item: &Value| completed(item).is_some_and(|v| v["activity"] == "carry");
        assert!(!is_carry(&item));
        item["aggregatedOutput"] = json!("found");
        item["status"] = json!("failed");
        assert!(!is_carry(&item));
        item["status"] = json!("completed");
        item["exitCode"] = json!(1);
        assert!(!is_carry(&item));
        item["exitCode"] = json!(0);
        assert!(is_carry(&item));
        let mut change = json!({"type":"fileChange","status":"inProgress","changes":[{"path":r"C:\temp\wave.gd","diff":"sensitive"}]});
        assert_eq!(started(&change).unwrap()["activity"], "edit");
        assert!(!is_carry(&change));
        change["status"] = json!("completed");
        let result = completed(&change).unwrap();
        assert_eq!(result["file"], "wave.gd");
        assert_eq!(result["activity"], "carry");
        assert_eq!(result["count"], 1);
        assert!(!result.to_string().contains("sensitive"));
        change["changes"] = json!([]);
        assert!(!is_carry(&change));
    }

    #[test]
    fn file_labels_are_bounded_display_names_only() {
        for path in [
            ".env",
            "test/.ssh/id_rsa",
            "/tmp/secrets.json",
            "../private.pem",
            "C:\\home\\.env.json",
            "/tmp/test\nblob.txt",
            "/tmp/[url]click.txt",
            "/srv/auth.json",
            "token.txt",
            "https://foo/?secret.txt",
        ] {
            assert!(leaf(path).is_none(), "unexpected label");
        }
        assert!(leaf(&("A".repeat(128) + ".rs")).is_none());
        assert_eq!(leaf("C:\\projects\\tide pool.txt"), Some("tide pool.txt"));
        assert_eq!(leaf("/home/puffin/海岸.gd"), Some("海岸.gd"));
    }
}

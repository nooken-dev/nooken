//! Project metadata, explicit message attachments and the CLI's own model list.
//! There is no API token here. All account decisions stay in the signed-in CLI.
use super::{Session, cli, message};
use crate::{files, jobs::Context};
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    path::{Path, PathBuf},
    sync::mpsc,
    time::{Duration, Instant, SystemTime},
};

pub(crate) fn input(root: &Path, args: &Value, prompt: &str) -> Result<Value, String> {
    let mut parts = vec![json!({"type":"text","text":prompt,"text_elements":[]})];
    for id in args["photos"].as_array().into_iter().flatten() {
        if parts.len() > 4 {
            return Err("Choose at most four pictures.".into());
        }
        let id = id.as_str().ok_or("Choose a picture in the world.")?;
        let info = files::info(root, id)?;
        if info["kind"] != "photo" {
            return Err("Choose a picture with a preview.".into());
        }
        let path = PathBuf::from(
            info["preview"]
                .as_str()
                .ok_or("There is no preview for this picture.")?,
        );
        let dir = root.join("Objects").join(id);
        if path != dir.join("preview.png")
            || dir.is_symlink()
            || path.is_symlink()
            || !path
                .canonicalize()
                .ok()
                .zip(root.canonicalize().ok())
                .is_some_and(|(p, r)| p.starts_with(r))
        {
            return Err("Select a picture stored on this island.".into());
        }
        parts.push(json!({"type":"localImage","path":path}));
    }
    Ok(Value::Array(parts))
}

type Snapshot = BTreeMap<String, (u64, SystemTime)>;

// Compare metadata on edit turns so command-line edits can be opened too.
// No file contents are indexed or sent. Ignore incomplete scans, since a
// timeout for a large folder should never be presented as a mass change.
pub(crate) fn snapshot(ctx: &Context, project: &Path) -> Option<Snapshot> {
    let started = Instant::now();
    let walker = ignore::WalkBuilder::new(project)
        .follow_links(false)
        .git_global(false)
        .require_git(false)
        .max_depth(Some(28))
        .filter_entry(|entry| {
            !matches!(
                entry.file_name().to_str(),
                Some(
                    "target"
                        | "node_modules"
                        | "dist"
                        | "__pycache__"
                        | "vendor"
                        | "bin"
                        | "obj"
                        | "build"
                )
            )
        })
        .build();
    let mut names = Snapshot::new();
    for entry in walker {
        if ctx.cancelled() || names.len() >= 10000 || started.elapsed() > Duration::from_millis(400)
        {
            return None;
        }
        let Ok(entry) = entry else { continue };
        if !entry.file_type().is_some_and(|x| x.is_file()) {
            continue;
        }
        let Some(name) = entry.file_name().to_str().filter(|n| files::text_file(n)) else {
            continue;
        };
        if name.starts_with('.') {
            continue;
        }
        let Ok(meta) = entry.metadata() else { continue };
        let Ok(modified) = meta.modified() else {
            continue;
        };
        if let Ok(path) = entry.path().strip_prefix(project)
            && let Some(path) = path.to_str()
        {
            names.insert(path.replace('\\', "/"), (meta.len(), modified));
        }
    }
    Some(names)
}

pub(crate) fn changes(
    ctx: &Context,
    project: &Path,
    start: Option<Snapshot>,
    paths: &mut Vec<String>,
) {
    if let Some(start) = start
        && let Some(now) = snapshot(ctx, project)
    {
        for (name, signature) in now {
            if paths.len() >= 80 {
                break;
            }
            if Some(&signature) != start.get(&name) && !paths.contains(&name) {
                paths.push(name);
            }
        }
    }
}

pub fn models(ctx: &Context, project: &Path) -> Result<Value, String> {
    let exe = cli().ok_or("Install Codex CLI and sign in first.")?;
    let mut api = Session::new(&exe, project)?;
    api.initialize()?;
    let started = Instant::now();
    let mut out = vec![];
    while !ctx.cancelled() && started.elapsed() < Duration::from_secs(18) {
        let msg = match api.read.recv_timeout(Duration::from_millis(125)) {
            Ok(v) => v,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            Err(_) => return Err("Couldn’t ask Codex for available models.".into()),
        };
        if !msg["method"].is_null() {
            continue;
        }
        if let Some(e) = msg["error"]["message"].as_str() {
            return Err(message(e));
        }
        let mut cursor = Value::Null;
        match msg["id"].as_u64() {
            Some(1) => api.send(json!({"method":"initialized"}))?,
            Some(2) => {
                let list = &msg["result"];
                for m in list["data"].as_array().into_iter().flatten() {
                    if m["hidden"] == true || !m["model"].is_string() {
                        continue;
                    }
                    let levels: Vec<_> = m["supportedReasoningEfforts"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .filter_map(|e| e["reasoningEffort"].as_str())
                        .collect();
                    out.push(json!({"name":m["displayName"],"model":m["model"],"description":m["description"],
                        "efforts":levels,"default":m["defaultReasoningEffort"],"selected":m["isDefault"]==true,
                        "vision":m["inputModalities"].as_array().is_none_or(|a|a.iter().any(|v|v=="image"))}));
                }
                cursor = list["nextCursor"].clone();
                if cursor.as_str().is_none_or(|s| s.is_empty()) || out.len() >= 150 {
                    return Ok(json!({"models":out}));
                }
            }
            _ => continue,
        }
        api.send(json!({"id":2,"method":"model/list","params":{"limit":50,"cursor":cursor,"includeHidden":false}}))?;
    }
    Err("Couldn’t load the model list. Check the CLI sign-in or keep the default.".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn indices_compare_code_writes_without_reading_content() {
        let temp = tempfile::tempdir().unwrap();
        let p = temp.path();
        let ctx = Context::isolated();
        std::fs::write(p.join("site.rs"), "fn main(){}").unwrap();
        let start = snapshot(&ctx, p);
        std::fs::write(p.join("site.rs"), "fn main(){ println!(\"account\"); }").unwrap();
        std::fs::create_dir(p.join("target")).unwrap();
        std::fs::write(p.join("target/generated.js"), "generated").unwrap();
        std::fs::write(p.join("report.md"), "report").unwrap();
        std::fs::write(p.join(".credentials.md"), "private").unwrap();
        let mut paths = vec!["report.md".to_owned()];
        changes(&ctx, p, start, &mut paths);
        assert_eq!(paths, ["report.md", "site.rs"])
    }
    #[test]
    fn photos_must_be_managed_previews() {
        let temp = tempfile::tempdir().unwrap();
        let p = temp.path();
        let args = json!({"photos":["../elsewhere"]});
        assert!(input(p, &args, "test").is_err());
        let code = files::execute(
            &Context::isolated(),
            p,
            "import",
            &json!({"name":"test.txt","text":"Hello"}),
        )
        .unwrap();
        assert!(input(p, &json!({"photos":[code["asset"]]}), "test").is_err());
        let photo = p.join("mountain.png");
        image::RgbImage::new(5, 5).save(&photo).unwrap();
        let item =
            files::execute(&Context::isolated(), p, "import", &json!({"path":photo})).unwrap();
        let body = input(p, &json!({"photos":[item["asset"]]}), "test").unwrap();
        assert_eq!(body[1]["type"], "localImage");
        assert!(body[1]["path"].as_str().unwrap().ends_with("preview.png"));
        assert_eq!(body[0]["text"], "test")
    }
}

//! Read-only, bounded project search. Never dispatch a shell, follow links,
//! search the island vault, or send entire project files to the editor.
use crate::files;
use ignore::{
    WalkBuilder,
    gitignore::{Gitignore, GitignoreBuilder},
};
use regex::{Regex, RegexBuilder};
use serde_json::{Value, json};
use std::{
    borrow::Cow,
    fs::{self, File},
    io::Read,
    os::windows::fs::MetadataExt,
    path::Path,
    sync::atomic::{AtomicBool, Ordering},
    time::{Duration, Instant},
};

const FILE_LIMIT: u64 = 8 * 1024 * 1024;
const BYTE_LIMIT: u64 = 256 * 1024 * 1024;
const MAX_FILES: usize = 50_000;
const MAX_HITS: usize = 320;
const DEADLINE: Duration = Duration::from_secs(15);
const CANCELLED: &str = "Project search cancelled.";

fn pattern(query: &Value) -> Result<Regex, String> {
    let text = query["query"].as_str().ok_or("Enter some text to find.")?;
    if text.is_empty() || text.len() > 768 || text.contains(['\n', '\r', '\0']) {
        return Err("Search one line at a time, up to 768 bytes.".into());
    }
    let source = if query["regex"] == true {
        text.to_owned()
    } else {
        regex::escape(text)
    };
    let source = if query["wholeWord"] == true {
        // Half boundaries also support punctuation at either edge of a query.
        format!(r"\b{{start-half}}(?:{source})\b{{end-half}}")
    } else {
        source
    };
    RegexBuilder::new(&source)
        .case_insensitive(query["matchCase"] != true)
        .size_limit(2 * 1024 * 1024)
        .dfa_size_limit(2 * 1024 * 1024)
        .nest_limit(48)
        .build()
        .map_err(|err| {
            let desc = err.to_string();
            let hint = desc
                .lines()
                .last()
                .unwrap_or("invalid expression")
                .trim_start_matches("error: ");
            format!("Check your pattern. {hint}")
        })
}

fn glob(root: &Path, value: &Value) -> Result<Option<Gitignore>, String> {
    let value = value.as_str().unwrap_or("").trim();
    if value.is_empty() {
        return Ok(None);
    }
    let msg = "Choose a file pattern like src/** or *.{ts,js}.";
    if value.len() > 300 || value.contains(['\n', '\r', '\0']) || value.starts_with(['!', '#']) {
        return Err(msg.into());
    }
    let mut parser = GitignoreBuilder::new(root);
    parser.case_insensitive(true).map_err(|_| msg)?;
    parser
        .add_line(None, &value.replace('\\', "/"))
        .map_err(|_| msg)?;
    Ok(Some(parser.build().map_err(|_| msg)?))
}

fn keep(e: &ignore::DirEntry) -> bool {
    if e.depth() == 0 {
        return true;
    }
    if e.path_is_symlink() {
        return false;
    }
    let Some(kind) = e.file_type() else {
        return false;
    };
    if !kind.is_dir() {
        return kind.is_file();
    }
    let Some(name) = e.file_name().to_str() else {
        return false;
    };
    if matches!(
        name.to_ascii_lowercase().as_str(),
        ".git"
            | ".hg"
            | ".svn"
            | ".cache"
            | ".idea"
            | ".vs"
            | ".gradle"
            | ".nuxt"
            | ".next"
            | ".svelte-kit"
            | ".godot"
            | ".dart_tool"
            | ".turbo"
            | ".venv"
            | ".tox"
            | ".pytest_cache"
            | ".mypy_cache"
            | ".pnpm-store"
            | "__pycache__"
            | "node_modules"
            | "target"
            | "build"
            | "dist"
            | "out"
            | "coverage"
            | "vendor"
            | "venv"
    ) {
        return false;
    }
    fs::symlink_metadata(e.path()).is_ok_and(|m| !is_reparse(&m))
}

fn is_reparse(meta: &fs::Metadata) -> bool {
    const REPARSE_POINT: u32 = 0x400;
    meta.file_attributes() & REPARSE_POINT != 0
}

pub(super) fn read_text(root: &Path, path: &Path, limit: u64) -> Result<String, String> {
    let err = "This file is unavailable or outside the project.";
    let meta = fs::symlink_metadata(path).map_err(|_| err)?;
    if !meta.is_file()
        || is_reparse(&meta)
        || !path.canonicalize().is_ok_and(|p| p.starts_with(root))
    {
        return Err(err.into());
    }
    if meta.len() > limit {
        return Err("This file is too large for a preview.".into());
    }
    let mut raw = Vec::with_capacity(meta.len() as usize);
    File::open(path)
        .map_err(|_| err)?
        .take(limit + 1)
        .read_to_end(&mut raw)
        .map_err(|_| err)?;
    if raw.len() as u64 > limit {
        return Err("This file is too large for a preview.".into());
    }
    let invalid = "The preview supports UTF-8 text only.";
    if raw.contains(&0) {
        return Err(invalid.into());
    }
    String::from_utf8(raw).map_err(|_| invalid.into())
}

// Character boundaries are used only for the short preview. Editor columns
// are one-based UTF-16 offsets, including surrogate pairs and tabs.
fn preview(line: &str, start: usize, end: usize) -> [String; 3] {
    fn head(value: &str, n: usize) -> String {
        if let Some((i, _)) = value.char_indices().nth(n) {
            format!("{}…", &value[..i])
        } else {
            value.to_string()
        }
    }
    let before = line[..start].trim_start();
    let left = if let Some((i, _)) = before.char_indices().rev().nth(25) {
        format!("…{}", &before[i..])
    } else {
        before.to_string()
    };
    [
        left,
        head(&line[start..end], 78),
        head(line[end..].trim_end(), 52),
    ]
}

struct Scan<'a> {
    stop: &'a AtomicBool,
    began: Instant,
    matcher: Regex,
    results: Vec<Value>,
    limited: &'static str,
}

impl Scan<'_> {
    fn complete(&mut self) -> Result<bool, String> {
        if self.stop.load(Ordering::Relaxed) {
            return Err(CANCELLED.into());
        }
        if self.began.elapsed() > DEADLINE {
            self.limited = "time"
        }
        Ok(!self.limited.is_empty())
    }
    fn matches(&mut self, relative: &str, bytes: &str) -> Result<(), String> {
        let content = bytes.strip_prefix('\u{feff}').unwrap_or(bytes);
        let normalized = if content.contains('\r') {
            Cow::Owned(content.replace("\r\n", "\n").replace('\r', "\n"))
        } else {
            Cow::Borrowed(content)
        };
        let mut hash = None;
        for (i, line) in normalized.split('\n').enumerate() {
            if i % 256 == 0 && self.complete()? {
                break;
            }
            let (mut offset, mut column) = (0, 1);
            for m in self.matcher.find_iter(line) {
                if self.results.len() == MAX_HITS {
                    self.limited = "matches";
                    return Ok(());
                }
                if self.stop.load(Ordering::Relaxed) {
                    return Err(CANCELLED.into());
                }
                if self.began.elapsed() > DEADLINE {
                    self.limited = "time";
                    return Ok(());
                }
                let start = column + line[offset..m.start()].encode_utf16().count();
                let finish = start + m.as_str().encode_utf16().count();
                let hash =
                    hash.get_or_insert_with(|| blake3::hash(bytes.as_bytes()).to_hex().to_string());
                self.results.push(json!({
                    "relative":relative, "line":i+1,"column":start,"endColumn":finish,
                    "parts":preview(line,m.start(),m.end()),"hash":hash,
                }));
                offset = m.end();
                column = finish;
            }
        }
        Ok(())
    }
}

pub(super) fn run(project: &Path, args: &Value, stop: &AtomicBool) -> Result<Value, String> {
    let mut scan = Scan {
        stop,
        began: Instant::now(),
        matcher: pattern(args)?,
        results: vec![],
        limited: "",
    };
    let root = project
        .canonicalize()
        .map_err(|_| "This work corner is unavailable.")?;
    let include = glob(&root, &args["include"])?;
    let exclude = glob(&root, &args["exclude"])?;
    let mut scanned = 0usize;
    let mut skipped = 0usize;
    let mut total = 0;
    let walker = WalkBuilder::new(&root)
        .hidden(false)
        .git_global(false)
        .parents(false)
        .git_exclude(false)
        .follow_links(false)
        .require_git(false)
        .max_depth(Some(48))
        .filter_entry(keep)
        .sort_by_file_path(Path::cmp)
        .build();
    for result in walker {
        if scan.complete()? {
            break;
        }
        let Ok(entry) = result else {
            skipped += 1;
            continue;
        };
        if !entry.file_type().is_some_and(|kind| kind.is_file()) {
            continue;
        }
        let path = entry.path();
        let Some(name) = entry.file_name().to_str() else {
            continue;
        };
        if !files::text_file(name) {
            continue;
        }
        let Ok(rel) = path.strip_prefix(&root) else {
            continue;
        };
        let Some(rel) = rel.to_str() else {
            skipped += 1;
            continue;
        };
        if !super::relative_path(rel) {
            skipped += 1;
            continue;
        }
        if include
            .as_ref()
            .is_some_and(|g| !g.matched(path, false).is_ignore())
            || exclude
                .as_ref()
                .is_some_and(|g| g.matched(path, false).is_ignore())
        {
            continue;
        }
        if scanned + skipped >= MAX_FILES {
            scan.limited = "files";
            break;
        }
        let Ok(meta) = entry.metadata() else {
            skipped += 1;
            continue;
        };
        if meta.len() > FILE_LIMIT || is_reparse(&meta) {
            skipped += 1;
            continue;
        }
        total += meta.len();
        if total > BYTE_LIMIT {
            scan.limited = "bytes";
            break;
        }
        let Ok(text) = read_text(&root, path, FILE_LIMIT) else {
            skipped += 1;
            continue;
        };
        scanned += 1;
        scan.matches(&rel.replace('\\', "/"), &text)?;
    }
    Ok(json!({
        "matches":scan.results,"scanned":scanned,"skipped":skipped,"limited":scan.limited
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run_for(root: &Path, args: Value) -> Value {
        run(root, &args, &AtomicBool::new(false)).unwrap()
    }

    #[test]
    fn unicode_columns_follow_monaco_and_hash_original_bytes() {
        let dir = tempfile::tempdir().unwrap();
        let original = "\u{feff}🌞潮 café café\r\nÅß 🍊 CAFÉ\r庭 café";
        fs::write(dir.path().join("海.md"), original).unwrap();
        let found = run_for(dir.path(), json!({"query":"CAFÉ"}));
        let hits = found["matches"].as_array().unwrap();
        assert_eq!(hits.len(), 4);
        assert_eq!(hits[0]["line"], 1);
        assert_eq!(hits[0]["column"], 5);
        assert_eq!(hits[0]["endColumn"], 9);
        assert_eq!(hits[0]["parts"], json!(["🌞潮 ", "café", " café"]));
        assert_eq!(hits[1]["column"], 10);
        assert_eq!(hits[2]["line"], 2);
        assert_eq!(hits[2]["column"], 7);
        assert_eq!(hits[3]["line"], 3);
        assert_eq!(hits[3]["column"], 3);
        assert_eq!(
            hits[0]["hash"],
            blake3::hash(original.as_bytes()).to_hex().to_string()
        );
        let exact = run_for(dir.path(), json!({"query":"CAFÉ","matchCase":true}));
        assert_eq!(exact["matches"].as_array().unwrap().len(), 1);
    }

    #[test]
    fn glob_filters_regex_and_whole_words_skip_generated_or_binary_files() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        for folder in [
            "src",
            "target",
            ".git",
            "node_modules",
            ".godot",
            "BUILD",
            "dist",
            ".venv",
            "coverage",
            "skipped",
        ] {
            fs::create_dir(root.join(folder)).unwrap();
            fs::write(root.join(folder).join("map.ts"), "tide").unwrap();
        }
        fs::write(root.join(".gitignore"), "ignored.md\nskipped/\n").unwrap();
        fs::write(root.join("ignored.md"), "tide").unwrap();
        fs::write(root.join("無効.ts"), b"tide\xfe").unwrap();
        fs::write(root.join("binary.ts"), b"tide\0data").unwrap();
        fs::write(root.join("src/a.ts"), "tide-17 highTide tide 🦦TIDE!").unwrap();
        fs::write(root.join("README.md"), "tide").unwrap();
        let found = run_for(root, json!({"query":"tide","wholeWord":true}));
        assert_eq!(found["matches"].as_array().unwrap().len(), 5, "{found}");
        assert_eq!(found["skipped"], 2);
        let found = run_for(
            root,
            json!({"query":"tide","include":"src/**","exclude":"*.ts"}),
        );
        assert_eq!(found["matches"].as_array().unwrap().len(), 0);
        let found = run_for(
            root,
            json!({"query":r"tide-\d+","regex":true,"include":"*.{ts,js}"}),
        );
        assert_eq!(found["matches"].as_array().unwrap().len(), 1, "{found}");
        assert_eq!(found["matches"][0]["relative"], "src/a.ts");
        assert_eq!(found["matches"][0]["parts"][1], "tide-17");
    }

    #[test]
    fn caps_work_and_rejects_invalid_queries() {
        let d = tempfile::tempdir().unwrap();
        let root = d.path();
        fs::write(root.join("many.md"), "🌱".repeat(800)).unwrap();
        File::create(root.join("large.txt"))
            .unwrap()
            .set_len(FILE_LIMIT + 1)
            .unwrap();
        let result = run_for(root, json!({"query":"🌱"}));
        assert_eq!(result["limited"], "matches");
        assert_eq!(result["skipped"], 1);
        assert_eq!(result["matches"].as_array().unwrap().len(), MAX_HITS);
        assert_eq!(result["matches"][319]["column"], 639);
        let args = json!({"query":".+","regex":true});
        assert!(
            run_for(root, args.clone())["matches"][0]["parts"][1]
                .as_str()
                .unwrap()
                .ends_with('…')
        );
        assert_eq!(
            run(root, &args, &AtomicBool::new(true)).unwrap_err(),
            CANCELLED
        );
        for bad in [
            json!({"query":""}),
            json!({"query":"\\","regex":true}),
            json!({"query":"a\nb"}),
            json!({"query":"ok","include":"#skip"}),
        ] {
            assert!(run(root, &bad, &AtomicBool::new(false)).is_err())
        }
    }
}

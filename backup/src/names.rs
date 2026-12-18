//! The backup boundary is a physical directory allowlist. Nothing in a JSON
//! file (in particular a linked project path) can ask us to read another file.
use anyhow::{Result, bail, ensure};
use std::{
    collections::HashMap,
    path::{Component, Path, Prefix},
};
use uuid::Uuid;

pub const MAX_ENTRIES: usize = 300_000;
pub const MAX_PATH: usize = 8_192;
const MAX_NAMES: usize = 64 * 1024 * 1024;
const MAX_DEPTH: usize = 96;
const PREFS: &[&str] = &[
    "island.json",
    "island.last.json",
    "settings.json",
    "browser.json",
    "projects.json",
    "devices.json",
    "tasks.json",
    "journal.json",
    "patterns.json",
];
const DIRS: &[&str] = &["Objects", "Studio", "Field Notes", "Corners", "MeetingArt"];

pub fn leaf(s: &str) -> Result<()> {
    ensure!(
        !s.is_empty()
            && !s.ends_with(['.', ' '])
            && s.encode_utf16().count() <= 255
            && !s
                .chars()
                .any(|ch| ch.is_control() || r#"\/:*?"<>|"#.contains(ch)),
        "Unsupported Windows file name {s:?}."
    );
    // Win32 looks at the portion before the first dot, even with an extension.
    let stem = s
        .split('.')
        .next()
        .unwrap_or_default()
        .trim_end_matches(' ')
        .to_ascii_uppercase();
    let numbered = stem
        .strip_prefix("COM")
        .or_else(|| stem.strip_prefix("LPT"));
    ensure!(
        !matches!(
            &*stem,
            "AUX" | "CON" | "PRN" | "NUL" | "CLOCK$" | "CONIN$" | "CONOUT$"
        ) && !numbered.is_some_and(|n| n.chars().count() == 1 && "0123456789¹²³".contains(n)),
        "Reserved Windows device name {s:?}."
    );
    Ok(())
}

pub fn absolute(path: &Path) -> Result<()> {
    let mut parts = path.components();
    ensure!(
        matches!(parts.next(), Some(Component::Prefix(p)) if matches!(p.kind(), Prefix::Disk(_)))
            && matches!(parts.next(), Some(Component::RootDir)),
        "Choose an absolute path on a local drive."
    );
    for p in parts {
        let Component::Normal(p) = p else {
            bail!("Choose a path without parent traversal.")
        };
        leaf(
            p.to_str()
                .ok_or_else(|| anyhow::anyhow!("Invalid Unicode path."))?,
        )?;
    }
    Ok(())
}

pub fn archive_path(path: &Path) -> Result<()> {
    absolute(path)?;
    let s = path.to_str().unwrap_or_default();
    ensure!(
        !s.ends_with(['/', '\\'])
            && path
                .extension()
                .is_some_and(|e| e.eq_ignore_ascii_case("baybackup")),
        "Choose a file ending in .baybackup."
    );
    Ok(())
}

pub fn temporary(leaf: &str) -> bool {
    let Some((base, ext)) = leaf.rsplit_once('.') else {
        return false;
    };
    if !matches!(ext, "temp" | "part") {
        return false;
    }
    let id = base.rsplit('.').next().unwrap_or_default();
    // bridge::save::atomic and file export include a hyphenated UUID suffix.
    id.len() == 36 && Uuid::try_parse(id).is_ok()
}

/// Check one entry. A child is only admitted through its already admitted parent.
pub fn included(rel: &str, dir: bool) -> bool {
    let Some((top, rest)) = rel.split_once('/') else {
        return if dir {
            DIRS.contains(&rel)
        } else {
            PREFS.contains(&rel)
        };
    };
    if !DIRS.contains(&top) {
        return false;
    }
    let name = rest.rsplit('/').next().unwrap_or_default();
    if top == "MeetingArt" {
        return !dir
            && rest.strip_suffix(".png").is_some_and(|hash| {
                hash.len() == 64 && hash.bytes().all(|b| b.is_ascii_hexdigit())
            });
    }
    if top == "Objects" {
        // Never skip a committed user file just because its own name looks temporary.
        if !rest.contains('/') {
            return dir && rest.len() == 32 && rest.bytes().all(|b| b.is_ascii_hexdigit());
        }
        // In content/ an unsaved atomic replacement can also have a UUID suffix.
        // The source walker checks the committed name before omitting one.
        return rest.split('/').nth(1) == Some("content") || !temporary(name);
    }
    // Never load external project paths, node_modules junctions or build caches.
    if dir {
        !matches!(
            &*name.to_ascii_lowercase(),
            "node_modules"
                | "__pycache__"
                | ".cache"
                | ".pytest_cache"
                | ".mypy_cache"
                | ".ruff_cache"
                | ".godot"
        )
    } else {
        !temporary(name)
    }
}

/// Shared policy for the writer, verifier and staging inventory. Require explicit
/// exact-case directory records so alternate spellings cannot be aliases.
#[derive(Default)]
pub struct Names {
    used: HashMap<String, Option<String>>,
    size: usize,
    world: bool,
}
impl Names {
    pub fn admit(&mut self, path: &str, directory: bool) -> Result<()> {
        ensure!(
            self.used.len() < MAX_ENTRIES,
            "Too many files in this backup."
        );
        self.size += path.len();
        ensure!(
            path.len() <= MAX_PATH
                && self.size <= MAX_NAMES
                && path.split('/').count() <= MAX_DEPTH,
            "A backup path or its index exceeds the supported limit."
        );
        for part in path.split('/') {
            leaf(part)?;
        }
        if let Some((parent, _)) = path.rsplit_once('/') {
            ensure!(
                self.used
                    .get(&parent.to_uppercase())
                    .and_then(Option::as_deref)
                    == Some(parent),
                "Missing or ambiguous backup directory for {path:?}."
            );
        }
        ensure!(
            included(path, directory),
            "Unexpected file in the backup at {path:?}."
        );
        ensure!(
            self.used
                .insert(path.to_uppercase(), directory.then(|| path.to_owned()))
                .is_none(),
            "Two backup entries refer to the same Windows path at {path:?}."
        );
        self.world |= matches!(path, "island.json" | "island.last.json");
        Ok(())
    }

    pub fn finish(&self) -> Result<()> {
        ensure!(
            self.world,
            "There is no saved island here yet. Close Puffin Bay after saving."
        );
        Ok(())
    }
}

//! Inspect a local Git working copy. No shell, hooks, network transport,
//! checkout, staging or automatic index writes. Only status entries may be
//! compared. The WebView cannot request arbitrary refs, objects or paths.
//! Keep libgit2 on the session's joined workers. Its per-thread resources
//! must be released before Godot unloads this Windows extension.
use git2::{Delta, DiffDelta, ObjectType, Oid, Repository, RepositoryOpenFlags, StatusOptions};
use serde_json::{Value, json};
use std::path::{Path, PathBuf};

const MAX_ENTRIES: usize = 800;
const MAX_BYTES: u64 = 2 * 1024 * 1024;
const NO_REPO: &str = "Choose a work corner at the root of a Git repository.";
const CHANGED: &str = "The changes on disk moved. Refresh Git to check again.";
const UNSUPPORTED: &str = "This preview supports UTF-8 text up to 2 MiB per side.";

struct Entry {
    relative: String,
    previous: Option<String>,
    group: &'static str,
    label: &'static str,
    original: Oid,
    // Unstaged rows compare the current project file with its index blob.
    updated: Option<Oid>,
}
impl Entry {
    fn new(delta: DiffDelta<'_>, staged: bool) -> Option<Self> {
        let label = match delta.status() {
            Delta::Added => "Added",
            Delta::Deleted => "Deleted",
            Delta::Modified => "Modified",
            Delta::Renamed => "Renamed",
            Delta::Copied => "Copied",
            Delta::Untracked => "Untracked",
            Delta::Conflicted => "Conflict",
            Delta::Typechange => "Type changed",
            Delta::Unreadable => "Unreadable",
            _ => return None,
        };
        let group = match delta.status() {
            Delta::Untracked => "untracked",
            Delta::Conflicted => "conflict",
            _ if staged => "staged",
            _ => "working",
        };
        let old = delta.old_file();
        let updated = delta.new_file();
        let path = if delta.status() == Delta::Deleted {
            old.path()
        } else {
            updated.path()
        }?;
        let name = path.to_str()?;
        if !super::relative_path(name) {
            return None;
        }
        let previous = if delta.status() == Delta::Renamed {
            old.path()
                .and_then(Path::to_str)
                .map(|s| s.replace('\\', "/"))
        } else {
            None
        };
        Some(Self {
            relative: name.replace('\\', "/"),
            previous,
            group,
            label,
            original: old.id(),
            updated: (staged || delta.status() == Delta::Deleted).then_some(updated.id()),
        })
    }

    fn info(&self) -> Value {
        json!({"relative":self.relative,"previous":self.previous,"group":self.group,"label":self.label})
    }

    fn compare(&self, repo: &Repository, root: &Path) -> Result<Value, String> {
        let path = root.join(&self.relative);
        let (old, new, labels) = if self.group == "conflict" {
            let index = repo.index().map_err(|_| CHANGED)?;
            let side = |stage| {
                index
                    .get_path(Path::new(&self.relative), stage)
                    .map_or(Oid::zero(), |entry| entry.id)
            };
            (
                blob(repo, side(2))?,
                blob(repo, side(3))?,
                ["Ours", "Theirs"],
            )
        } else {
            let old = blob(repo, self.original)?;
            let new = if let Some(id) = self.updated {
                blob(repo, id)?
            } else {
                super::search::read_text(root, &path, MAX_BYTES)?
            };
            let labels = match self.group {
                "staged" => ["HEAD", "Staged"],
                "untracked" => ["Empty", "Untracked"],
                _ => ["Index", "Working tree"],
            };
            (old, new, labels)
        };
        let openable = path.is_file()
            && path
                .file_name()
                .and_then(|s| s.to_str())
                .is_some_and(crate::files::text_file)
            && !path.is_symlink()
            && path.canonicalize().is_ok_and(|p| p.starts_with(root));
        Ok(json!({"original":old,"modified":new,"labels":labels,"openable":openable}))
    }
}

fn blob(repo: &Repository, id: Oid) -> Result<String, String> {
    if id.is_zero() {
        return Ok(String::new());
    }
    let (size, kind) = repo
        .odb()
        .and_then(|db| db.read_header(id))
        .map_err(|_| CHANGED)?;
    if size as u64 > MAX_BYTES || kind != ObjectType::Blob {
        return Err(UNSUPPORTED.into());
    }
    let blob = repo.find_blob(id).map_err(|_| CHANGED)?;
    if blob.is_binary() || blob.content().contains(&0) {
        return Err(UNSUPPORTED.into());
    }
    Ok(std::str::from_utf8(blob.content())
        .map_err(|_| UNSUPPORTED)?
        .to_owned())
}

fn open(project: &Path) -> Result<(Repository, PathBuf), String> {
    let root = project
        .canonicalize()
        .map_err(|_| "This work corner is unavailable.")?;
    let dotgit = root.join(".git");
    if !dotgit.exists() || dotgit.is_symlink() {
        return Err(NO_REPO.into());
    }
    let repo = Repository::open_ext(
        project,
        RepositoryOpenFlags::NO_SEARCH,
        std::iter::empty::<&str>(),
    )
    .map_err(|_| "Unable to open Git for this work corner.")?;
    let workdir = repo
        .workdir()
        .ok_or(NO_REPO)?
        .canonicalize()
        .map_err(|_| NO_REPO)?;
    if workdir != root {
        return Err(NO_REPO.into());
    }
    Ok((repo, root))
}

fn branch(repo: &Repository) -> String {
    if let Ok(head) = repo.head() {
        if head.is_branch() {
            return head.shorthand().unwrap_or("Local branch").to_owned();
        }
        if let Some(id) = head.target() {
            return format!("Detached · {}", &id.to_string()[..8]);
        }
    }
    repo.find_reference("HEAD")
        .ok()
        .and_then(|r| {
            r.symbolic_target()
                .and_then(|s| s.strip_prefix("refs/heads/"))
                .map(str::to_owned)
        })
        .unwrap_or_else(|| "New repository".into())
}

pub(super) fn run(project: &Path, pick: Option<(&str, &str)>) -> Result<Value, String> {
    let (repo, root) = open(project)?;
    let mut options = StatusOptions::new();
    options
        .include_untracked(true)
        .include_ignored(false)
        .include_unmodified(false)
        .include_unreadable(true)
        .recurse_untracked_dirs(true)
        .exclude_submodules(true)
        .update_index(false)
        .renames_head_to_index(true)
        .renames_index_to_workdir(false);
    let status = repo
        .statuses(Some(&mut options))
        .map_err(|_| "Git couldn’t read this working copy.")?;
    let mut entries: Vec<Value> = Vec::new();
    let mut limited = false;
    'items: for change in status.iter() {
        let conflict = change.status().is_conflicted();
        let sides = [
            (change.head_to_index(), true),
            (change.index_to_workdir(), false),
        ];
        for (delta, staged) in sides {
            let Some(row) = delta.and_then(|d| Entry::new(d, staged)) else {
                continue;
            };
            if let Some((file, group)) = pick {
                if file == row.relative && group == row.group {
                    return row.compare(&repo, &root);
                }
            } else {
                if entries.len() == MAX_ENTRIES {
                    limited = true;
                    break 'items;
                }
                entries.push(row.info());
            }
            if conflict {
                break;
            }
        }
    }
    if pick.is_some() {
        return Err(CHANGED.into());
    }
    Ok(json!({"branch":branch(&repo),"entries":entries,"limited":limited}))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn status_is_local_and_new_repository_is_supported() {
        let d = tempfile::tempdir().unwrap();
        let root = d.path();
        assert_eq!(run(root, None).unwrap_err(), NO_REPO);
        let _repo = Repository::init(root).unwrap();
        fs::write(root.join("notes.md"), "new").unwrap();
        let list = run(root, None).unwrap();
        assert!(!list["branch"].as_str().unwrap().is_empty());
        assert_eq!(list["entries"][0]["relative"], "notes.md");
        let preview = run(root, Some(("notes.md", "untracked"))).unwrap();
        assert_eq!(preview["original"], "");
        assert_eq!(preview["modified"], "new");
        fs::create_dir(root.join("other")).unwrap();
        assert_eq!(run(&root.join("other"), None).unwrap_err(), NO_REPO);
    }

    #[test]
    fn separate_staged_working_deleted_and_untracked_without_mutations() {
        let d = tempfile::tempdir().unwrap();
        let root = d.path();
        let repo = Repository::init(root).unwrap();
        let mut index = repo.index().unwrap();
        let original = "fn greet() { /* 🌻 */ }\n";
        let mut add = |name: &str, text: &str| {
            fs::write(root.join(name), text).unwrap();
            index.add_path(Path::new(name)).unwrap();
        };
        add("海.rs", original);
        add("remove.md", "Yesterday");
        add("formerly.ts", "const name = 'Bay';");
        add(".gitignore", "ignored.md\n");
        index.write().unwrap();
        let who = git2::Signature::now("Fixture", "dev@example.invalid").unwrap();
        let tree = repo.find_tree(index.write_tree().unwrap()).unwrap();
        let first = repo
            .commit(Some("HEAD"), &who, &who, "Test baseline", &tree, &[])
            .unwrap();
        fs::write(root.join("海.rs"), "fn greet() { /* Stage */ }\n").unwrap();
        fs::rename(root.join("formerly.ts"), root.join("now.ts")).unwrap();
        index.remove_path(Path::new("formerly.ts")).unwrap();
        index.add_path(Path::new("now.ts")).unwrap();
        index.add_path(Path::new("海.rs")).unwrap();
        index.write().unwrap();
        fs::write(root.join("海.rs"), "fn greet() { /* Today */ }\n").unwrap();
        fs::remove_file(root.join("remove.md")).unwrap();
        fs::write(root.join("ignored.md"), "should not appear").unwrap();
        fs::write(root.join("binary.ts"), b"Not\0text").unwrap();
        let index_path = repo.path().join("index");
        let data = fs::read(&index_path).unwrap();
        let mtime = fs::metadata(&index_path).unwrap().modified().unwrap();
        let list = run(root, None).unwrap();
        let entries = list["entries"].as_array().unwrap();
        assert!(!list.to_string().contains("ignored.md"));
        assert!(
            entries
                .iter()
                .any(|r| r["relative"] == "now.ts" && r["previous"] == "formerly.ts"),
            "{list}"
        );
        let read = |name: &str, group: &str| run(root, Some((name, group))).unwrap();
        let staged = read("海.rs", "staged");
        let working = read("海.rs", "working");
        assert_eq!(staged["original"], original);
        assert_eq!(staged["modified"], working["original"]);
        assert!(working["modified"].as_str().unwrap().contains("Today"));
        let deleted = read("remove.md", "working");
        assert_eq!(deleted["original"], "Yesterday");
        assert_eq!(deleted["modified"], "");
        assert_eq!(deleted["openable"], false);
        assert!(run(root, Some(("binary.ts", "untracked"))).is_err());
        assert!(run(root, Some((".git/config", "staged"))).is_err());
        assert!(run(root, Some(("ignored.md", "untracked"))).is_err());
        assert_eq!(repo.head().unwrap().target(), Some(first));
        assert_eq!(fs::read(&index_path).unwrap(), data);
        assert_eq!(
            fs::metadata(&index_path).unwrap().modified().unwrap(),
            mtime
        );
    }
}

use crate::{drawer, files, jobs::Context};
use serde_json::{Value, json};
use std::{fs, os::unix::fs::symlink, path::PathBuf};

struct Island {
    root: tempfile::TempDir,
    project: PathBuf,
    ctx: Context,
}

impl Island {
    fn new() -> Self {
        let root = tempfile::tempdir().unwrap();
        let project = root.path().join("Studio");
        fs::create_dir(&project).unwrap();
        Self {
            root,
            project,
            ctx: Context::isolated(),
        }
    }

    fn call(&self, mut args: Value) -> Result<Value, String> {
        args["project"] = json!(self.project);
        drawer::execute(&self.ctx, self.root.path(), &args)
    }

    fn asset(&self) -> Value {
        files::bring(&self.ctx, self.root.path(), "Safe.md", &b"hello"[..], 5).unwrap()["asset"]
            .clone()
    }
}

#[test]
fn linux_drawer_reads_only_registered_files_without_following_links() {
    let f = Island::new();
    let safe = f.project.join("docs");
    let outside = f.root.path().join("outside");
    fs::create_dir(&safe).unwrap();
    fs::create_dir(&outside).unwrap();
    fs::write(safe.join("Safe.md"), "hello").unwrap();
    fs::write(outside.join("Safe.md"), "other").unwrap();
    fs::write(f.project.join("token.json"), "private").unwrap();
    symlink(&outside, f.project.join("redirect")).unwrap();
    symlink(outside.join("Safe.md"), f.project.join("file.md")).unwrap();
    let scan = f.call(json!({"action":"scan"})).unwrap();
    assert_eq!(scan["entries"].as_array().unwrap().len(), 1);
    let mut row = scan["entries"][0].clone();
    assert_eq!(row["relative"], "docs/Safe.md");
    assert_eq!(row["pinnable"], true);
    row["action"] = json!("import");
    let asset = f.call(row.clone()).unwrap()["asset"].clone();
    fs::rename(&safe, f.project.join("moved")).unwrap();
    symlink(&outside, &safe).unwrap();
    assert!(f.call(row).is_err());
    assert!(
        f.call(json!({"action":"export","asset":asset,"folder":"docs/child"}))
            .is_err()
    );
    assert!(!outside.join("child").exists());
}

#[test]
fn linux_drawer_preserves_dangling_destination_symlinks() {
    let f = Island::new();
    let outside = f.root.path().join("unrelated");
    symlink(&outside, f.project.join("Safe.md")).unwrap();
    let reply = f
        .call(json!({"action":"export","asset":f.asset()}))
        .unwrap();
    assert_eq!(reply["relative"], "Safe (2).md");
    assert_eq!(fs::read(f.project.join("Safe (2).md")).unwrap(), b"hello");
    assert!(f.project.join("Safe.md").is_symlink());
    assert!(!outside.exists());
}

#[test]
fn source_pin_accepts_only_regular_project_text() {
    let f = Island::new();
    let open = |base: &std::path::Path, relative: &str| {
        drawer::project_text(f.root.path(), base, relative)
    };
    let doc = f.project.join("笔记.md");
    fs::write(&doc, "hello").unwrap();
    assert_eq!(open(&f.project, "笔记.md").unwrap(), doc);
    for (name, bytes) in [
        ("data.txt", &b"x\0y"[..]),
        ("bad.md", b"\xff"),
        ("note.rs", b"password=placeholder_only"),
        ("key.pem", b"text"),
        ("secret.txt", b"text"),
        ("ignore.bin", b"text"),
    ] {
        fs::write(f.project.join(name), bytes).unwrap();
        assert!(open(&f.project, name).is_err(), "{name}");
    }
    fs::File::create(f.project.join("huge.md"))
        .unwrap()
        .set_len(8 * 1024 * 1024 + 1)
        .unwrap();
    assert!(open(&f.project, "huge.md").is_err());
    assert!(open(&f.project, "../outside.md").is_err());
    let other = f.root.path().join("Other");
    fs::create_dir(&other).unwrap();
    fs::write(other.join("readme.md"), "unlinked").unwrap();
    assert!(open(&other, "readme.md").is_err());
    symlink(&other, f.project.join("link")).unwrap();
    assert!(open(&f.project, "link/readme.md").is_err());
    symlink(other.join("readme.md"), f.project.join("link.md")).unwrap();
    assert!(open(&f.project, "link.md").is_err());
    fs::hard_link(&doc, f.project.join("duplicate.md")).unwrap();
    assert!(open(&f.project, "笔记.md").is_err());
}

#[test]
fn ignored_files_stay_private_even_when_ignore_rules_change_after_selection() {
    let f = Island::new();
    let docs = f.project.join("docs");
    fs::create_dir(&docs).unwrap();
    fs::write(f.project.join(".gitignore"), "*.md\n").unwrap();
    fs::write(docs.join(".gitignore"), "!keep.md\n").unwrap();
    fs::write(docs.join("keep.md"), "yes").unwrap();
    fs::write(docs.join("ignore.md"), "no").unwrap();
    let scan = f.call(json!({"action":"scan"})).unwrap();
    assert_eq!(scan["entries"].as_array().unwrap().len(), 1);
    let mut row = scan["entries"][0].clone();
    assert_eq!(row["relative"], "docs/keep.md");
    row["action"] = json!("import");
    assert!(f.call(row.clone()).is_ok());
    fs::write(f.project.join(".ignore"), "docs/\n").unwrap();
    assert!(f.call(row).is_err());
    assert!(drawer::project_text(f.root.path(), &f.project, "docs/keep.md").is_err());
    assert!(
        f.call(json!({"action":"scan"})).unwrap()["entries"]
            .as_array()
            .unwrap()
            .is_empty()
    );
}

#[test]
fn imports_refuse_an_island_store_redirected_to_another_folder() {
    let f = Island::new();
    fs::write(f.project.join("sample.md"), "ok").unwrap();
    let mut row = f.call(json!({"action":"scan"})).unwrap()["entries"][0].clone();
    row["action"] = json!("import");
    let other = f.root.path().join("unrelated");
    fs::create_dir(&other).unwrap();
    symlink(&other, f.root.path().join("Objects")).unwrap();
    assert!(f.call(row).is_err());
    assert_eq!(fs::read_dir(other).unwrap().count(), 0);
}

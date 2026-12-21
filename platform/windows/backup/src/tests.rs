//! Every test owns a disposable GameOS directory beneath the build tree.
//! Tests do not resolve or access the Windows user's actual application data.
use super::*;
use crate::{archive::Entry, ops::backup};
use std::{
    collections::BTreeMap,
    fs::{self, File, OpenOptions},
    path::Path,
};
use tempfile::TempDir;

const OBJECT: &str = "Objects/0123456789abcdef0123456789abcdef";
const OMITTED: &[&str] = &[
    "Browser/Default/Cookies",
    "Workbench/Cache/raw",
    "Reading/Default/Login Data",
    "Preview/thumb.png",
    "Welcome/gift.md",
    "Imports/picture.jpg",
    "Downloads/video.mp4",
    "Patterns/design.png",
    "Snapshots/design.png",
    "logs/godot.log",
    "Objects/0123456789abcdef0123456789abcdef/content/movie.00001111-1111-2222-3333-444455556666.temp",
    "Objects/0123456789abcdef0123456789abcdef.part/content/file",
    "Credentials.json",
    "projects.abcd1234-1234-5678-abcd-111111111111.temp",
    "Studio/node_modules/dependency/file",
    "Studio/__pycache__/cached",
    "Field Notes/.cache/cache",
    "Corners/Photos/.godot/imported/example",
];

struct Rig {
    dir: TempDir,
    root: PathBuf,
    pack: PathBuf,
}
fn put(path: &Path, bytes: &[u8]) -> Result<()> {
    fs::create_dir_all(path.parent().unwrap())?;
    fs::write(path, bytes)?;
    Ok(())
}
impl Rig {
    fn new() -> Result<Self> {
        let scratch = Path::new(env!("CARGO_MANIFEST_DIR")).join("target/fixture");
        fs::create_dir_all(&scratch)?;
        let dir = tempfile::Builder::new()
            .prefix("island-")
            .tempdir_in(&scratch)?;
        let root = dir.path().join("GameOS").join("Puffin Bay");
        let pack = dir.path().join("A new island 岛.baybackup");
        put(&root.join(".gameos.lock"), b"")?;
        put(&root.join("island.json"), br#"{"revision":7,"objects":[]}"#)?;
        Ok(Self { dir, root, pack })
    }
    fn open(&self) -> Result<OpenBackup> {
        OpenBackup::verify(&self.pack)
    }
    fn save(&self) -> Result<()> {
        backup(&self.root, &self.pack)?;
        Ok(())
    }
    fn marker(&self) -> PathBuf {
        self.root.join("island.json")
    }
    fn install(&self, pack: &mut OpenBackup) -> Result<Option<PathBuf>> {
        pack.restore(&self.root, &pack.confirm())
    }
    fn stage_count(&self) -> Result<usize> {
        Ok(fs::read_dir(self.root.parent().unwrap())?
            .flatten()
            .filter(|e| {
                e.file_name()
                    .to_string_lossy()
                    .starts_with("Puffin Bay.stage ")
            })
            .count())
    }
}

#[test]
fn restore_preserves_every_managed_byte_and_an_intact_previous_profile() -> Result<()> {
    let rig = Rig::new()?;
    let root = &rig.root;
    let mut wanted = BTreeMap::new();
    wanted.insert("island.json".to_string(), fs::read(rig.marker())?);
    wanted.insert(
        format!("MeetingArt/{}.png", "ab".repeat(32)),
        b"banner".to_vec(),
    );
    for name in [
        "island.last",
        "settings",
        "browser",
        "projects",
        "devices",
        "tasks",
        "journal",
        "patterns",
    ] {
        wanted.insert(
            format!("{name}.json"),
            format!(r#"{{"test":"{name}","linked":"../../outside"}}"#).into_bytes(),
        );
    }
    wanted.insert(
        format!("{OBJECT}/content/我的录像.tmp"),
        (0..1_135_493).map(|i| (i % 251) as u8).collect(),
    );
    wanted.insert(
        format!("{OBJECT}/object.json"),
        r#"{"kind":"tape","filename":"我的录像.tmp"}"#.as_bytes().to_vec(),
    );
    wanted.insert(
        format!("{OBJECT}/Versions/000001-abcd.rev"),
        vec![0, 99, 245, 0],
    );
    for name in ["thumb.png", "preview.png"] {
        wanted.insert(format!("{OBJECT}/{name}"), b"image".to_vec());
    }
    wanted.insert("Studio/src/game.rs".into(), b"fn main() {}".to_vec());
    wanted.insert("Studio/.git/HEAD".into(), b"local only".to_vec());
    wanted.insert(
        "Field Notes/Outline.md".into(),
        "café 🍏".as_bytes().to_vec(),
    );
    wanted.insert("Corners/Photos/draft.part".into(), Vec::new());
    fs::create_dir_all(root.join("Studio/Empty folder"))?;
    for (name, data) in &wanted {
        put(&root.join(name), data)?;
    }
    for name in OMITTED {
        put(&root.join(name), b"DO NOT DUPLICATE")?;
    }
    put(
        &rig.dir.path().join("outside/index.txt"),
        b"DO NOT DUPLICATE",
    )?;

    let first = backup(root, &rig.pack)?;
    assert_eq!(
        first.bytes,
        wanted.values().map(|b| b.len() as u64).sum::<u64>()
    );
    let raw = fs::read(&rig.pack)?;
    assert!(!raw.windows(16).any(|w| w == b"DO NOT DUPLICATE"));
    assert_eq!(blake3::hash(&raw[..raw.len() - 32]), first.digest);
    let mut selected = rig.open()?;
    assert_eq!(selected.checked.digest, first.digest);
    assert_eq!(
        selected
            .checked
            .parts
            .iter()
            .filter(|e| !e.entry.directory)
            .count(),
        wanted.len()
    );
    for part in &selected.checked.parts {
        if let Some(digest) = part.hash {
            assert_eq!(digest, blake3::hash(&wanted[&part.entry.name]));
        }
    }

    put(&rig.marker(), b"Newer island data")?;
    put(&root.join("Unknown/Everything.bin"), b"preserve me")?;
    let old = rig.install(&mut selected)?.unwrap();
    assert_eq!(fs::read(old.join("island.json"))?, b"Newer island data");
    assert_eq!(
        fs::read(old.join("Unknown/Everything.bin"))?,
        b"preserve me"
    );
    for name in OMITTED {
        assert!(!root.join(name).exists(), "{name}");
        assert_eq!(fs::read(old.join(name))?, b"DO NOT DUPLICATE");
    }
    for (name, data) in &wanted {
        assert_eq!(fs::read(root.join(name))?, *data, "{name}");
    }
    assert!(root.join("Studio/Empty folder").is_dir());
    let second = rig.install(&mut selected)?.unwrap();
    assert_ne!(old, second);
    assert_eq!(fs::read(old.join("island.json"))?, b"Newer island data");
    assert_eq!(fs::read(second.join("island.json"))?, wanted["island.json"]);
    assert_eq!(
        fs::read(rig.dir.path().join("outside/index.txt"))?,
        b"DO NOT DUPLICATE"
    );
    assert_eq!(rig.stage_count()?, 0);
    Ok(())
}

#[test]
fn restore_into_missing_profile_and_handle_previous_save_only() -> Result<()> {
    let rig = Rig::new()?;
    fs::rename(rig.marker(), rig.root.join("island.last.json"))?;
    rig.save()?;
    let mut archive = rig.open()?;
    fs::rename(rig.root.parent().unwrap(), rig.dir.path().join("original"))?;
    assert!(rig.install(&mut archive)?.is_none());
    assert!(rig.root.join("island.last.json").is_file());
    assert!(!rig.marker().exists());
    Ok(())
}

#[test]
fn explicit_approval_and_same_profile_are_required_before_staging() -> Result<()> {
    let rig = Rig::new()?;
    rig.save()?;
    let mut selected = rig.open()?;
    put(&rig.marker(), b"current")?;
    for reply in ["", "restore", "RESTORE", "yes", "RESTORE NO"] {
        assert!(selected.restore(&rig.root, reply).is_err());
    }
    let different = rig.dir.path().join("Elsewhere/Puffin Bay");
    assert!(selected.restore(&different, &selected.confirm()).is_err());
    assert!(!different.exists());
    assert_eq!(rig.stage_count()?, 0);
    assert_eq!(fs::read(rig.marker())?, b"current");
    let mixed_case = PathBuf::from(rig.root.to_string_lossy().to_uppercase());
    selected.check_profile(&mixed_case)?;
    Ok(())
}

#[test]
fn both_game_locks_and_open_writers_block_changes() -> Result<()> {
    let rig = Rig::new()?;
    let gate = rig.root.parent().unwrap().join(".puffinbay-transfer.lock");
    for path in [gate.clone(), rig.root.join(".gameos.lock")] {
        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(path)?;
        file.try_lock()?;
        assert!(rig.save().is_err());
        assert!(!rig.pack.exists());
    }
    let writer = OpenOptions::new().write(true).open(rig.marker())?;
    assert!(rig.save().is_err());
    drop(writer);
    rig.save()?;
    let mut selected = rig.open()?;
    for path in [gate, rig.root.join(".gameos.lock")] {
        let lock = File::open(path)?;
        lock.try_lock()?;
        assert!(rig.install(&mut selected).is_err());
        assert_eq!(rig.stage_count()?, 0);
    }
    assert!(OpenOptions::new().write(true).open(&rig.pack).is_err());
    assert!(fs::rename(&rig.pack, rig.dir.path().join("renamed")).is_err());
    Ok(())
}

#[test]
fn refusal_for_existing_targets_inside_profile_and_empty_save() -> Result<()> {
    let rig = Rig::new()?;
    put(&rig.pack, b"keep this backup")?;
    assert!(rig.save().is_err());
    assert_eq!(fs::read(&rig.pack)?, b"keep this backup");
    let inside = rig.root.join("nested.baybackup");
    assert!(backup(&rig.root, &inside).is_err());
    assert!(!inside.exists());
    let empty = rig.root.parent().unwrap().join("New Empty");
    fs::create_dir(&empty)?;
    assert!(backup(&empty, &rig.dir.path().join("empty.baybackup")).is_err());
    Ok(())
}

#[test]
fn corrupt_data_and_untrusted_lengths_never_reach_staging() -> Result<()> {
    let rig = Rig::new()?;
    rig.save()?;
    let clean = fs::read(&rig.pack)?;
    let mut cases = vec![
        clean[..11].to_vec(),
        clean[..clean.len() - 1].to_vec(),
        b"PK\x03\x04".to_vec(),
    ];
    let mut extra = clean.clone();
    extra.push(2);
    cases.push(extra);
    for offset in [
        0,
        23,
        archive::HEADER - 1,
        archive::HEADER,
        archive::HEADER + 10,
        clean.len() - 65,
        clean.len() - 43,
        clean.len() - 1,
    ] {
        let mut damaged = clean.clone();
        damaged[offset] ^= 0x80;
        cases.push(damaged);
    }
    for bytes in cases {
        put(&rig.pack, &bytes)?;
        assert!(rig.open().is_err());
        assert_eq!(rig.stage_count()?, 0);
    }
    Ok(())
}

fn forged(rig: &Rig, names: &[(&str, bool)]) -> Result<()> {
    let entries: Vec<_> = names
        .iter()
        .map(|&(name, directory)| Entry {
            name: name.into(),
            directory,
            bytes: 0,
        })
        .collect();
    let mut file = File::create(&rig.pack)?;
    let tag = archive::profile_tag(&rig.root);
    archive::write(&mut file, tag, entries.iter(), |_| {
        Ok(File::open(rig.marker())?)
    })?;
    Ok(())
}

#[test]
fn valid_checksums_do_not_bypass_path_and_type_checks() -> Result<()> {
    let rig = Rig::new()?;
    for bad in [
        "Studio/../outside.txt",
        "Studio/./self.txt",
        "Studio//malformed",
        "Studio/target.",
        "Studio/com1.aaa",
        "Studio/LPT²",
        "Studio/conout$.txt",
        "Studio/aux .txt",
        "Studio/name ",
        "Studio/file:stream",
        "Studio/unterminated\0",
        "Studio/c:\\bad",
        "Studio/missing/child",
        "Studio/.cache",
        "studio/case",
        "Studio/foo\\bar",
        "C:/Windows",
        "/absolute",
        "//network",
        "Browser",
        ".gameos.lock",
        "unsafe.json",
    ] {
        let dir = bad == "Studio/.cache";
        forged(
            &rig,
            &[("island.json", false), ("Studio", true), (bad, dir)],
        )?;
        assert!(rig.open().is_err(), "{bad}");
    }
    for group in [
        vec![("island.json", true)],
        vec![("Studio", true)],
        vec![("island.json", false), ("island.json", false)],
        vec![
            ("island.json", false),
            ("Studio", true),
            ("Studio/File", false),
            ("Studio/FILE", false),
        ],
        vec![
            ("island.json", false),
            ("Studio", true),
            ("Studio/foo", false),
            ("Studio/foo/bar", false),
        ],
    ] {
        forged(&rig, &group)?;
        assert!(rig.open().is_err());
    }
    assert!(!rig.dir.path().join("outside.txt").exists());
    Ok(())
}

#[test]
fn unsafe_windows_targets_are_rejected_before_io() {
    for path in [
        r"C:\new\..\outside.baybackup",
        r"\\network\share\x.baybackup",
        r"\\?\C:\file.baybackup",
        r"\\.\PhysicalDrive0",
        r"\dir\x.baybackup",
        r"relative.baybackup",
        r"C:drive-relative.baybackup",
        r"C:\folder\xa.baybackup:ads",
        r"C:\denied.\x.baybackup",
        r"C:\NUL.baybackup",
        r"C:\hello.zip",
    ] {
        assert!(names::archive_path(Path::new(path)).is_err(), "{path}");
    }
    assert!(names::archive_path(Path::new(r"D:\Folder\My 📷 album.baybackup")).is_ok());
}

#[test]
fn hard_links_to_excluded_files_cannot_enter_a_backup() -> Result<()> {
    let rig = Rig::new()?;
    put(&rig.root.join("Browser/Cookies"), b"excluded")?;
    fs::create_dir(rig.root.join("Studio"))?;
    fs::hard_link(
        rig.root.join("Browser/Cookies"),
        rig.root.join("Studio/alias"),
    )?;
    assert!(rig.save().is_err());
    assert!(!rig.pack.exists());
    Ok(())
}

#[test]
fn unrelated_linked_project_is_ignored_but_reparse_points_in_owned_paths_fail() -> Result<()> {
    let rig = Rig::new()?;
    let other = rig.dir.path().join("external");
    put(&other.join("test.txt"), b"external file")?;
    let link = rig.root.join("Studio");
    if std::os::windows::fs::symlink_dir(&other, &link).is_err() {
        // Creating a junction doesn't need developer mode. Use an isolated
        // no-profile process and literal paths rather than constructing script text.
        use std::os::windows::process::CommandExt;
        let output = std::process::Command::new("powershell.exe")
            .args(["-NoProfile","-NonInteractive", "-Command",
                "New-Item -ItemType Junction -Path $env:PB_TEST_LINK -Target $env:PB_TEST_FOLDER | Out-Null"])
            .env("PB_TEST_LINK", &link)
            .env("PB_TEST_FOLDER", &other)
            .creation_flags(0x08000000)
            .output()?;
        ensure!(output.status.success(), "Cannot create test junction.");
    }
    assert!(rig.save().is_err());
    assert!(win::pin(&link).is_err());
    assert!(!rig.pack.exists());
    assert_eq!(fs::read(other.join("test.txt"))?, b"external file");
    Ok(())
}

#[test]
fn a_changed_source_is_rejected_after_the_initial_inventory() -> Result<()> {
    let rig = Rig::new()?;
    let known = tree::Inventory::scan(&rig.root, false)?;
    let path = rig.marker();
    let content = fs::read(&path)?;
    fs::rename(&path, rig.dir.path().join("old.json"))?;
    fs::write(&path, content)?;
    assert!(known.open(&rig.root, &known.entries[0]).is_err());
    Ok(())
}

#[test]
fn staging_verification_failure_leaves_the_current_island_in_place() -> Result<()> {
    let rig = Rig::new()?;
    rig.save()?;
    let mut selected = rig.open()?;
    put(&rig.marker(), b"newest version")?;
    selected.checked.parts[0].hash = Some(blake3::hash(b"unexpected bytes"));
    let refused = rig.install(&mut selected).unwrap_err();
    assert!(format!("{refused:#}").contains("before changing"));
    assert_eq!(fs::read(rig.marker())?, b"newest version");
    assert_eq!(rig.stage_count()?, 1);
    Ok(())
}

#[test]
fn failed_second_rename_puts_the_previous_island_back() -> Result<()> {
    let rig = Rig::new()?;
    let stage = rig.dir.path().join("stage");
    let rollback = rig.dir.path().join("rollback");
    put(&stage.join("island.json"), b"staged")?;
    let old = win::directory(&rig.root, true)?;
    let next = win::directory(&stage, true)?;
    let _busy_child = win::input(&stage.join("island.json"))?;
    let failure = ops::commit(Some(&old), &next, &rig.root, &rollback).unwrap_err();
    assert!(format!("{failure:#}").contains("put back"));
    assert!(!rollback.exists());
    assert!(rig.marker().is_file());
    assert_eq!(fs::read(stage.join("island.json"))?, b"staged");
    Ok(())
}

#[test]
fn game_startup_race_preserves_every_folder_including_new_logs() -> Result<()> {
    let rig = Rig::new()?;
    let previous = fs::read(rig.marker())?;
    let stage = rig.dir.path().join("stage");
    let rollback = rig.dir.path().join("rollback");
    put(&stage.join("island.json"), b"staged")?;
    let old = win::directory(&rig.root, true)?;
    let next = win::directory(&stage, true)?;
    win::publish(&old, &rollback)?;
    put(&rig.root.join("logs/godot.log"), b"another process")?;
    let failure = ops::finish_commit(Some(&old), &next, &rig.root, &rollback).unwrap_err();
    assert!(format!("{failure:#}").contains("prior island is safe"));
    assert_eq!(fs::read(rollback.join("island.json"))?, previous);
    assert_eq!(fs::read(stage.join("island.json"))?, b"staged");
    assert_eq!(
        fs::read(rig.root.join("logs/godot.log"))?,
        b"another process"
    );
    Ok(())
}

#[test]
fn coincident_rollback_directory_is_never_taken_over() -> Result<()> {
    let rig = Rig::new()?;
    let stage = rig.dir.path().join("stage");
    let rollback = rig.dir.path().join("rollback");
    put(&stage.join("island.json"), b"staged")?;
    put(&rollback.join("old.txt"), b"keep")?;
    let old = win::directory(&rig.root, true)?;
    let next = win::directory(&stage, true)?;
    assert!(ops::commit(Some(&old), &next, &rig.root, &rollback).is_err());
    assert_eq!(fs::read(rollback.join("old.txt"))?, b"keep");
    assert_eq!(fs::read(stage.join("island.json"))?, b"staged");
    assert!(rig.marker().is_file());
    Ok(())
}

#[test]
fn archive_publication_never_replaces_a_racing_file() -> Result<()> {
    let rig = Rig::new()?;
    let partial = rig.dir.path().join("pending.partial");
    let mut file = win::output(&partial)?;
    file.write_all(b"new")?;
    file.sync_all()?;
    put(&rig.pack, b"another backup")?;
    assert!(win::publish(&file, &rig.pack).is_err());
    assert_eq!(fs::read(&rig.pack)?, b"another backup");
    win::discard_partial(&file)?;
    drop(file);
    assert!(!partial.exists());
    Ok(())
}

#[test]
fn verify_command_only_reads_the_selected_synthetic_file() -> Result<()> {
    let rig = Rig::new()?;
    rig.save()?;
    let before = fs::read(&rig.pack)?;
    run(&[OsString::from("verify"), rig.pack.as_os_str().to_owned()])?;
    run(&[
        "--from-game".into(),
        "verify".into(),
        rig.pack.as_os_str().to_owned(),
    ])?;
    assert_eq!(fs::read(&rig.pack)?, before);
    assert!(run(&[OsString::from("--silent-restore")]).is_err());
    assert!(run(&["restore".into(), "name".into(), "--yes".into()]).is_err());
    assert!(
        run(&[
            "--from-game".into(),
            "restore".into(),
            "name".into(),
            "--yes".into()
        ])
        .is_err()
    );
    Ok(())
}
#[test]
fn a_committed_asset_with_a_temp_suffix_still_round_trips() -> Result<()> {
    let rig = Rig::new()?;
    let name = "real.00001111-1111-2222-3333-444455556666.temp";
    let asset = rig.root.join(OBJECT);
    let current = asset.join("content").join(name);
    put(
        &asset.join("object.json"),
        format!(r#"{{"filename":"{name}"}}"#).as_bytes(),
    )?;
    put(&current, b"deliberate file")?;
    rig.save()?;
    let mut selected = rig.open()?;
    put(&current, b"edited")?;
    rig.install(&mut selected)?;
    assert_eq!(fs::read(current)?, b"deliberate file");
    Ok(())
}

#[test]
fn resolved_directory_check_uses_complete_components() -> Result<()> {
    let rig = Rig::new()?;
    let deep = rig.root.join("Browser/Cache");
    let sibling = rig.root.parent().unwrap().join("Puffin Bay backups");
    fs::create_dir_all(&deep)?;
    fs::create_dir_all(&sibling)?;
    let root = win::directory(&rig.root, false)?;
    assert!(win::contains(&root, &root)?);
    assert!(win::contains(&root, &win::container(&deep)?)?);
    assert!(!win::contains(&root, &win::container(&sibling)?)?);
    assert!(backup(&rig.root, &deep.join("bad.baybackup")).is_err());
    assert!(backup(&rig.root, &sibling.join("valid.baybackup")).is_ok());
    Ok(())
}

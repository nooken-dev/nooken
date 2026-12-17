//! Pin the registered project and resolve children relative to open directories.
//! No transfer follows a link, reopens a checked source by name, or overwrites
//! a destination that appeared during the copy.
use super::{
    CANCELLED, INVALID, MAX_DEPTH, PROJECT, Result, TRAVERSAL, allowed, check_contents, normal,
    project, segments, unused_name,
};
use crate::{files, jobs::Context};
use ignore::gitignore::{Gitignore, GitignoreBuilder};
#[cfg(target_os = "linux")]
use rustix::fs::{ResolveFlags, openat2};
use rustix::{
    fs::{
        AtFlags, CWD, Dir, Mode, OFlags, RenameFlags, mkdirat, openat, renameat_with, statat,
        unlinkat,
    },
    io::Errno,
};
use serde_json::{Value, json};
use std::{
    fs::{File, Metadata},
    io::Read,
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
};
use uuid::Uuid;

pub(super) struct Pins(File);

#[cfg(target_os = "linux")]
fn directory(path: &Path) -> Result<File> {
    openat2(
        CWD,
        path,
        OFlags::RDONLY | OFlags::DIRECTORY | OFlags::CLOEXEC,
        Mode::empty(),
        ResolveFlags::NO_SYMLINKS,
    )
    .map(File::from)
    .map_err(|_| TRAVERSAL.into())
}

#[cfg(target_os = "linux")]
fn child(dir: &File, name: &str, flags: OFlags) -> rustix::io::Result<File> {
    openat2(
        dir,
        name,
        flags | OFlags::CLOEXEC,
        Mode::empty(),
        ResolveFlags::BENEATH | ResolveFlags::NO_SYMLINKS | ResolveFlags::NO_XDEV,
    )
    .map(File::from)
}

#[cfg(target_os = "macos")]
fn directory(path: &Path) -> Result<File> {
    let flags = OFlags::RDONLY | OFlags::DIRECTORY | OFlags::CLOEXEC | OFlags::NOFOLLOW_ANY;
    openat(CWD, path, flags, Mode::empty())
        .map(File::from)
        .map_err(|_| TRAVERSAL.into())
}

#[cfg(target_os = "macos")]
fn child(dir: &File, name: &str, flags: OFlags) -> rustix::io::Result<File> {
    // Darwin has no openat2. Resolve exactly one component against the
    // pinned parent, disallow links and verify the opened device.
    if matches!(name, "" | "." | "..") || name.contains('/') {
        return Err(Errno::INVAL);
    }
    let flags = flags | OFlags::CLOEXEC | OFlags::NOFOLLOW_ANY;
    let file = File::from(openat(dir, name, flags, Mode::empty())?);
    if file.metadata().map_err(|_| Errno::IO)?.dev() != dir.metadata().map_err(|_| Errno::IO)?.dev()
    {
        return Err(Errno::XDEV);
    }
    Ok(file)
}

fn subdirectory(dir: &File, name: &str, create: bool) -> Result<File> {
    let flags = OFlags::RDONLY | OFlags::DIRECTORY;
    match child(dir, name, flags) {
        Err(Errno::NOENT) if create => match mkdirat(dir, name, Mode::RWXU) {
            Ok(()) | Err(Errno::EXIST) => child(dir, name, flags),
            Err(_) => return Err("Could not create this folder.".into()),
        },
        other => other,
    }
    .map_err(|_| TRAVERSAL.into())
}

// The island's shared staging code creates files by path in its own store.
// Reject a redirected store before handing off a project file.
pub(super) fn check_store(root: &Path) -> Result<()> {
    subdirectory(&directory(root)?, "Objects", true)?;
    Ok(())
}

fn regular(dir: &File, name: &str) -> Result<File> {
    // Nonblocking avoids hanging a worker if a FIFO replaces a file.
    let file = child(
        dir,
        name,
        OFlags::RDONLY | OFlags::NONBLOCK | OFlags::NOCTTY,
    )
    .map_err(|_| INVALID)?;
    let meta = file.metadata().map_err(|_| INVALID)?;
    if !meta.is_file() || meta.nlink() != 1 {
        return Err(INVALID.into());
    }
    Ok(file)
}

pub(super) fn stamp(hash: &mut blake3::Hasher, meta: &Metadata) {
    hash.update(&meta.dev().to_le_bytes());
    hash.update(&meta.ino().to_le_bytes());
    hash.update(&meta.mtime().to_le_bytes());
    hash.update(&meta.mtime_nsec().to_le_bytes());
    hash.update(&meta.ctime().to_le_bytes());
    hash.update(&meta.ctime_nsec().to_le_bytes());
}

impl Pins {
    pub(super) fn open(path: &Path, canonical: &Path) -> Result<Self> {
        if path != canonical
            || ["/dev", "/proc", "/sys"]
                .iter()
                .any(|root| path.starts_with(root))
        {
            return Err(PROJECT.into());
        }
        directory(path).map(Self)
    }

    fn destination(&self, parts: &[&str]) -> Result<File> {
        if !parts.iter().all(|p| allowed(p, true)) {
            return Err(TRAVERSAL.into());
        }
        let mut dir = self.0.try_clone().map_err(|_| TRAVERSAL)?;
        for &part in parts {
            dir = subdirectory(&dir, part, true)?;
        }
        Ok(dir)
    }

    pub(super) fn read(&self, rest: &[&str], name: &str) -> Result<File> {
        let mut dir = self.0.try_clone().map_err(|_| TRAVERSAL)?;
        let mut prefix = PathBuf::new();
        let mut ignores = vec![];
        for &part in rest {
            ignores.push(rules(&dir, &prefix)?);
            prefix.push(part);
            if !allowed(part, true) || ignored(&ignores, &prefix, true) {
                return Err(TRAVERSAL.into());
            }
            dir = subdirectory(&dir, part, false)?;
        }
        ignores.push(rules(&dir, &prefix)?);
        if ignored(&ignores, &prefix.join(name), false) {
            return Err(INVALID.into());
        }
        regular(&dir, name)
    }
}

/// Source pins refer to current contents rather than a past scan. Revalidate
/// the registered folder and the text itself immediately before editor launch.
pub(crate) fn project_text(root: &Path, base: &Path, relative: &str) -> Result<PathBuf> {
    const LIMIT: u64 = 8 * 1024 * 1024;
    let (path, pins) = project(root, &json!({"project":base}))?;
    let parts = segments(relative)?;
    let (name, rest) = parts.split_last().ok_or(TRAVERSAL)?;
    if !allowed(name, false) || !files::text_file(name) {
        return Err(INVALID.into());
    }
    let mut file = pins.read(rest, name)?;
    if file.metadata().map_err(|_| INVALID)?.len() > LIMIT {
        return Err("Choose a text file up to 8 MiB.".into());
    }
    check_contents(&mut file, name)?;
    let mut text = String::new();
    file.take(LIMIT + 1)
        .read_to_string(&mut text)
        .map_err(|_| INVALID)?;
    if text.len() as u64 > LIMIT || text.contains('\0') {
        return Err(INVALID.into());
    }
    Ok(path.join(relative))
}

pub(super) fn send(
    ctx: &Context,
    root: &Path,
    _base: &Path,
    pins: &mut Pins,
    args: &Value,
) -> Result<Value> {
    let asset = args["asset"].as_str().ok_or(INVALID)?;
    if asset.len() != 32 || !asset.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(INVALID.into());
    }
    let vault = directory(&root.join("Objects").join(asset))?;
    let mut metadata = regular(&vault, "object.json")?;
    let info: Value =
        serde_json::from_reader((&mut metadata).take(64 * 1024)).map_err(|_| INVALID)?;
    let name = info["filename"]
        .as_str()
        .filter(|n| allowed(n, false))
        .ok_or(INVALID)?;
    let mut source = regular(&vault, &format!("content/{name}"))?;
    check_contents(&mut source, name)?;
    let len = source.metadata().map_err(|_| INVALID)?.len();
    if ctx.cancelled() {
        return Err(CANCELLED.into());
    }
    let folder = args["folder"].as_str().unwrap_or("");
    let parts = if folder.is_empty() {
        vec![]
    } else {
        segments(folder)?
    };
    let dest = pins.destination(&parts)?;
    let candidate = unused_name(name, |n| {
        match statat(&dest, n, AtFlags::SYMLINK_NOFOLLOW) {
            Ok(_) => Ok(true),
            Err(Errno::NOENT) => Ok(false),
            Err(_) => Err(TRAVERSAL.into()),
        }
    })?;
    let temp = format!(".{}.part", Uuid::new_v4());
    let mut out = File::from(
        openat(
            &dest,
            temp.as_str(),
            OFlags::WRONLY | OFlags::CREATE | OFlags::EXCL | OFlags::CLOEXEC,
            Mode::RUSR | Mode::WUSR,
        )
        .map_err(|e| e.to_string())?,
    );
    let result = (|| -> Result<()> {
        files::copy(ctx, source, &mut out, len)?;
        out.sync_all().map_err(|e| e.to_string())?;
        if ctx.cancelled() {
            return Err(CANCELLED.into());
        }
        renameat_with(
            &dest,
            temp.as_str(),
            &dest,
            candidate.as_str(),
            RenameFlags::NOREPLACE,
        )
        .map_err(|e| e.to_string())
    })();
    if let Err(e) = result {
        let _ = unlinkat(&dest, temp.as_str(), AtFlags::empty());
        return Err(e);
    }
    Ok(json!({"relative":Path::new(folder).join(&candidate),"bytes":len,"renamed":candidate!=name}))
}

// Walk by descriptor too. A normal pathname walker could read an unrelated
// directory (or its ignore file) after another program replaces an ancestor.
fn rules(dir: &File, prefix: &Path) -> Result<Gitignore> {
    let mut rules = GitignoreBuilder::new(prefix);
    for name in [".gitignore", ".ignore"] {
        let file = match child(
            dir,
            name,
            OFlags::RDONLY | OFlags::NONBLOCK | OFlags::NOCTTY,
        ) {
            Err(Errno::NOENT | Errno::LOOP) => continue,
            result => result.map_err(|_| INVALID)?,
        };
        let meta = file.metadata().map_err(|_| INVALID)?;
        if !meta.is_file() || meta.nlink() != 1 {
            continue;
        }
        let mut body = String::new();
        file.take(1_048_577)
            .read_to_string(&mut body)
            .map_err(|_| INVALID)?;
        if body.len() > 1_048_576 {
            return Err(INVALID.into());
        }
        for line in body.trim_start_matches('\u{feff}').lines() {
            let _ = rules.add_line(None, line);
        }
    }
    rules.build().map_err(|_| INVALID.into())
}

fn ignored(ignores: &[Gitignore], relative: &Path, dir: bool) -> bool {
    ignores
        .iter()
        .rev()
        .map(|rules| rules.matched(relative, dir))
        .find(|m| !m.is_none())
        .is_some_and(|m| m.is_ignore())
}

struct Scan<'a, F> {
    ctx: &'a Context,
    include: F,
    skipped: usize,
    ignores: Vec<Gitignore>,
}

impl<F: FnMut(&str, &Metadata) -> bool> Scan<'_, F> {
    fn visit(&mut self, dir: &File, prefix: &Path) -> Result<bool> {
        let mut sorted = vec![];
        for entry in Dir::read_from(dir).map_err(|_| TRAVERSAL)? {
            if self.ctx.cancelled() {
                return Err(CANCELLED.into());
            }
            let entry = entry.map_err(|_| TRAVERSAL)?;
            if let Ok(name) = entry.file_name().to_str()
                && normal(name)
            {
                sorted.push(name.to_owned());
            }
        }
        sorted.sort_unstable();
        self.ignores.push(rules(dir, prefix)?);
        for name in sorted {
            if self.ctx.cancelled() {
                return Err(CANCELLED.into());
            }
            #[cfg(target_os = "linux")]
            let flags = OFlags::PATH;
            #[cfg(target_os = "macos")]
            let flags = OFlags::RDONLY | OFlags::NONBLOCK | OFlags::NOCTTY;
            let Ok(meta) =
                child(dir, &name, flags).and_then(|file| file.metadata().map_err(|_| Errno::IO))
            else {
                self.skipped += 1;
                continue;
            };
            if !(meta.is_dir() || meta.is_file()) || !allowed(&name, meta.is_dir()) {
                continue;
            }
            let relative = prefix.join(&name);
            if ignored(&self.ignores, &relative, meta.is_dir()) {
                continue;
            }
            if meta.is_dir() && self.ignores.len() < MAX_DEPTH {
                if let Ok(sub) = child(dir, &name, OFlags::RDONLY | OFlags::DIRECTORY) {
                    if !self.visit(&sub, &relative)? {
                        return Ok(false);
                    }
                } else {
                    self.skipped += 1;
                }
            } else if meta.is_file()
                && meta.nlink() == 1
                && !(self.include)(relative.to_str().ok_or(TRAVERSAL)?, &meta)
            {
                return Ok(false);
            }
        }
        self.ignores.pop();
        Ok(true)
    }
}

impl Pins {
    pub(super) fn scan(
        &self,
        ctx: &Context,
        include: impl FnMut(&str, &Metadata) -> bool,
    ) -> Result<usize> {
        let mut scan = Scan {
            ctx,
            include,
            skipped: 0,
            ignores: vec![],
        };
        scan.visit(&self.0, Path::new(""))?;
        Ok(scan.skipped)
    }
}

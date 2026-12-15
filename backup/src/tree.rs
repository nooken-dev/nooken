//! Walk the owned roots without following links. Establish a second inventory
//! before publishing a backup and independently re-read the restored files.
use crate::{
    archive::{Copier, Entry, Verified},
    names::{self, Names},
    win::{self, Id, Stamp},
};
use anyhow::{Context, Result, ensure};
use std::{
    collections::HashMap,
    fs::{self, File},
    io::{self, Read, Seek, SeekFrom},
    path::Path,
};

// A real asset can itself have the same suffix used by an atomic write. Only
// a bounded, local sidecar can disambiguate it. No path in JSON is ever opened.
fn superseded_temp(parent: &Path, prefix: &str, leaf: &str) -> bool {
    if !prefix.starts_with("Objects/")
        || !prefix.ends_with("/content")
        || prefix.matches('/').count() != 2
        || !names::temporary(leaf)
    {
        return false;
    }
    let Some(owner) = parent.parent() else {
        return false;
    };
    let Ok(sidecar) = win::input(&owner.join("object.json")) else {
        return false;
    };
    let Ok(data) = serde_json::from_reader::<_, serde_json::Value>(sidecar.take(32 * 1024)) else {
        return false;
    };
    data.get("filename")
        .and_then(|f| f.as_str())
        .is_some_and(|s| s.to_uppercase() != leaf.to_uppercase())
}

#[derive(Default, PartialEq, Eq)]
pub struct Inventory {
    pub entries: Vec<Entry>,
    stamps: HashMap<String, Stamp>,
}

impl Inventory {
    pub fn scan(root: &Path, staging: bool) -> Result<Self> {
        let mut tree = Self::default();
        let mut names = Names::default();
        tree.walk(root, "", staging, &mut names)?;
        names.finish()?;
        tree.entries.sort_unstable_by(|a, b| a.name.cmp(&b.name));
        Ok(tree)
    }

    fn walk(
        &mut self,
        parent: &Path,
        prefix: &str,
        staging: bool,
        names: &mut Names,
    ) -> Result<()> {
        for result in fs::read_dir(parent)? {
            let item = result?;
            let leaf = item
                .file_name()
                .into_string()
                .map_err(|_| anyhow::anyhow!("Invalid Unicode name."))?;
            if !staging && superseded_temp(parent, prefix, &leaf) {
                continue;
            }
            let name = if prefix.is_empty() {
                leaf
            } else {
                format!("{prefix}/{leaf}")
            };
            let directory = item.file_type()?.is_dir();
            if !staging && !names::included(&name, directory) {
                // A link masquerading as an owned directory (or the reverse)
                // must cause a visible error rather than silently losing data.
                if !name.contains('/')
                    || (name.starts_with("Objects/") && name.matches('/').count() == 1)
                {
                    ensure!(
                        !names::included(&name, !directory),
                        "Expected a local file or folder at {name:?}. Links are unsupported."
                    );
                }
                continue;
            }
            names.admit(&name, directory)?;
            let path = item.path();
            let handle = if directory {
                win::directory(&path, false)?
            } else {
                win::input(&path)?
            };
            let stamp = win::stamp(&handle, directory)?;
            let bytes = if directory { 0 } else { stamp.bytes };
            self.stamps.insert(name.clone(), stamp);
            if directory {
                self.walk(&path, &name, staging, names)?;
            }
            self.entries.push(Entry {
                name,
                directory,
                bytes,
            });
        }
        Ok(())
    }

    pub fn open(&self, root: &Path, entry: &Entry) -> Result<File> {
        let _parents = parents(root, &entry.name, |p| self.stamps.get(p).map(|s| s.id))?;
        let src = win::input(&root.join(&entry.name))?;
        ensure!(
            Some(&win::stamp(&src, false)?) == self.stamps.get(&entry.name),
            "The document {:?} changed during backup. Please try again.",
            entry.name
        );
        Ok(src)
    }
}

/// Descend one component at a time. A successful check of a parent's name alone
/// is insufficient because it may have been replaced since the previous pass.
fn parents(root: &Path, name: &str, identify: impl Fn(&str) -> Option<Id>) -> Result<Vec<File>> {
    let mut pins = Vec::new();
    for (pos, _) in name.match_indices('/') {
        let rel = &name[..pos];
        let handle = win::directory(&root.join(rel), false)?;
        ensure!(
            Some(win::stamp(&handle, true)?.id) == identify(rel),
            "Directory {rel:?} changed."
        );
        pins.push(handle);
    }
    Ok(pins)
}

pub fn extract(file: &mut File, backup: &Verified, target: &Path) -> Result<()> {
    let mut created = HashMap::new();
    let mut copier = Copier::new("Restoring to a separate folder");
    for part in &backup.parts {
        let item = &part.entry;
        let path = target.join(&item.name);
        let _parents = parents(target, &item.name, |p| created.get(p).copied())?;
        let handle = if item.directory {
            fs::create_dir(&path).with_context(|| format!("Cannot create {}.", path.display()))?;
            win::directory(&path, false)?
        } else {
            let mut output = win::output(&path)?;
            file.seek(SeekFrom::Start(part.offset))?;
            let hash = copier.transfer(file, &mut output, item.bytes)?;
            ensure!(
                Some(hash) == part.hash,
                "Backup changed while restoring {:?}.",
                item.name
            );
            output.sync_all()?;
            output
        };
        created.insert(item.name.clone(), win::stamp(&handle, item.directory)?.id);
    }

    // Deliberately scan every staged path, even the normally excluded ones.
    let staged = Inventory::scan(target, true)?;
    ensure!(
        created.len() == staged.entries.len(),
        "Unexpected files in the staged island."
    );
    let mut copier = Copier::new("Checking restored files");
    for part in &backup.parts {
        let item = &part.entry;
        let actual = staged
            .stamps
            .get(&item.name)
            .context("A restored path is missing.")?;
        ensure!(
            Some(&actual.id) == created.get(&item.name),
            "A staged file changed."
        );
        if !item.directory {
            ensure!(
                actual.bytes == item.bytes,
                "Unexpected size for {:?}.",
                item.name
            );
            let mut input = staged.open(target, item)?;
            let hash = copier.transfer(&mut input, &mut io::sink(), item.bytes)?;
            ensure!(
                Some(hash) == part.hash,
                "Staged copy failed verification for {:?}.",
                item.name
            );
        }
    }
    ensure!(
        Inventory::scan(target, true)? == staged,
        "Staged island changed during verification."
    );
    Ok(())
}

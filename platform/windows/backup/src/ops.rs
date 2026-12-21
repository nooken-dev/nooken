//! Offline transactions. The normal game startup briefly takes the same
//! sibling gate before claiming its long-lived in-profile lock.
use crate::{
    archive::{self, Verified},
    names,
    tree::{self, Inventory},
    win,
};
use anyhow::{Context, Result, bail, ensure};
use std::{
    fs::{self, File},
    io::ErrorKind,
    path::{Path, PathBuf},
};
use uuid::Uuid;

fn present(path: &Path) -> Result<bool> {
    match fs::symlink_metadata(path) {
        Ok(_) => Ok(true),
        Err(err) if err.kind() == ErrorKind::NotFound => Ok(false),
        Err(err) => Err(err.into()),
    }
}

fn parent(path: &Path) -> Result<&Path> {
    path.parent()
        .context("Choose a file in an existing directory.")
}

struct Offline {
    _parents: Vec<File>,
    _gate: File,
    root: Option<File>,
    live: Option<File>,
}

impl Offline {
    fn enter(root: &Path, restoring: bool, archive_parents: &[File]) -> Result<Self> {
        names::absolute(root)?;
        let home = parent(root)?;
        let mut parents = win::pin(parent(home)?)?;
        if !present(home)? {
            ensure!(restoring, "There is no saved island here yet.");
            fs::create_dir(home)?;
        }
        parents.push(win::container(home)?);
        let gate = win::lock(&home.join(".puffinbay-transfer.lock"))?;
        let mut state = Self {
            _parents: parents,
            _gate: gate,
            root: None,
            live: None,
        };
        if present(root)? {
            // Compare file IDs, not strings. Windows may spell a path using
            // short names, a different drive mapping or different case.
            let existing = win::directory(root, false)?;
            let id = win::stamp(&existing, true)?.id;
            for handle in archive_parents {
                ensure!(
                    win::stamp(handle, true)?.id != id,
                    "Keep the backup outside Puffin Bay's data folder."
                );
            }
            if let Some(folder) = archive_parents.last() {
                ensure!(
                    !win::contains(&existing, folder)?,
                    "Keep the backup outside Puffin Bay's data folder."
                );
            }
            let lock = root.join(".gameos.lock");
            if present(&lock)? {
                state.live = Some(win::lock(&lock)?);
            }
            if restoring {
                drop(existing);
                let movable = win::directory(root, true)?;
                ensure!(
                    win::stamp(&movable, true)?.id == id,
                    "The saved island changed."
                );
                state.root = Some(movable);
            } else {
                state.root = Some(existing);
            }
        } else {
            ensure!(restoring, "There is no saved island here yet.");
        }
        Ok(state)
    }
}

pub fn backup(root: &Path, path: &Path) -> Result<Verified> {
    names::archive_path(path)?;
    let destination = parent(path)?;
    let parents = win::pin(destination)?;
    let _island = Offline::enter(root, false, &parents)?;
    ensure!(
        !present(path)?,
        "That file exists. Choose a new backup name."
    );
    let tree = Inventory::scan(root, false)?;
    let needed = archive::storage_needed(tree.entries.iter())?;
    win::check_space(destination, needed)?;
    let partial = destination.join(format!(".puffinbay-{}.partial", Uuid::new_v4()));
    let mut file = win::output(&partial)?;
    let result = (|| -> Result<Verified> {
        let tag = archive::profile_tag(root);
        let digest = archive::write(&mut file, tag, tree.entries.iter(), |item| {
            tree.open(root, item)
        })?;
        file.sync_all()?;
        let check = archive::verify(&mut file)?;
        ensure!(
            check.digest == digest && check.profile == tag && file.metadata()?.len() == needed,
            "The saved backup failed verification."
        );
        ensure!(
            Inventory::scan(root, false)? == tree,
            "Some island files changed while copying. Close other editors and try again."
        );
        win::publish(&file, path)?;
        Ok(check)
    })();
    if result.is_err() && win::discard_partial(&file).is_err() {
        return result
            .with_context(|| format!("An unfinished copy remains at {}.", partial.display()));
    }
    result
}

/// Retain the input file and directory handles from the first verification to
/// the last read. A picker selection can never be swapped after confirmation.
pub struct OpenBackup {
    parents: Vec<File>,
    file: File,
    pub checked: Verified,
}

impl OpenBackup {
    pub fn verify(path: &Path) -> Result<Self> {
        names::archive_path(path)?;
        let parents = win::pin(parent(path)?)?;
        let mut file = win::input(path)?;
        let checked = archive::verify(&mut file)?;
        Ok(Self {
            parents,
            file,
            checked,
        })
    }

    pub fn confirm(&self) -> String {
        format!(
            "RESTORE {}",
            self.checked.digest.to_hex()[..8].to_ascii_uppercase()
        )
    }

    pub fn check_profile(&self, root: &Path) -> Result<()> {
        ensure!(
            self.checked.profile == archive::profile_tag(root),
            "This backup came from another save path. Restore on the original PC and Windows account."
        );
        Ok(())
    }

    pub fn restore(&mut self, root: &Path, confirmation: &str) -> Result<Option<PathBuf>> {
        self.check_profile(root)?;
        ensure!(
            confirmation == self.confirm(),
            "Confirmation didn't match. Nothing was restored."
        );
        let session = Offline::enter(root, true, &self.parents)?;
        let home = parent(root)?;
        win::check_space(home, self.checked.bytes)?;
        let stamp = format!("{} {}", win::local_stamp(), Uuid::new_v4());
        let stage = home.join(format!("Puffin Bay.stage {stamp}"));
        let rollback = home.join(format!("Puffin Bay.rollback {stamp}"));
        fs::create_dir(&stage)?;
        let stage_handle = win::directory(&stage, true)?;
        tree::extract(&mut self.file, &self.checked, &stage).with_context(|| {
            format!("Restore stopped before changing the current island. Incomplete staging folder at {}.", stage.display())
        })?;

        // A locked descendant prevents directory renames on Windows. Keep the
        // sibling gate and both movable root handles throughout the commit.
        drop(session.live);
        commit(session.root.as_ref(), &stage_handle, root, &rollback)
            .with_context(|| format!("Verified staging folder retained at {}.", stage.display()))?;
        Ok(session.root.is_some().then_some(rollback))
    }
}

/// Rename only by handle and never replace a destination, even during recovery.
/// A newly launched Godot process can create its own logs directory before the
/// game lock runs. In that case preserve all three directories and explain it.
pub(crate) fn commit(
    old: Option<&File>,
    staged: &File,
    root: &Path,
    rollback: &Path,
) -> Result<()> {
    if let Some(current) = old {
        win::publish(current, rollback).context(
            "Could not set the current island aside. Close Puffin Bay and other editors.",
        )?;
    }
    finish_commit(old, staged, root, rollback)
}

pub(crate) fn finish_commit(
    old: Option<&File>,
    staged: &File,
    root: &Path,
    rollback: &Path,
) -> Result<()> {
    if let Err(err) = win::publish(staged, root) {
        if let Some(current) = old {
            if let Err(undo) = win::publish(current, root) {
                bail!(
                    "The prior island is safe at {}. A competing process may have recreated {}. \
                    Close Puffin Bay and all editors before retrying. No existing folder was overwritten. \
                    Installation failed ({err:#}). Moving the prior island back also failed ({undo:#}).",
                    rollback.display(),
                    root.display()
                );
            }
            return Err(err).context("Your prior island has been put back.");
        }
        return Err(err);
    }
    Ok(())
}

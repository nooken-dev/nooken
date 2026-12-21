//! Bounded text reads and serialized writes for island copies and linked project files.

use super::{file_path, leaf, msg, project_path, text_file};
use crate::save;
use serde::Serialize;
use serde_json::{Value, json};

use std::{
    fs,
    path::{Path, PathBuf},
    sync::Mutex,
};

/// The largest document the built-in text editor will process.
const TEXT_LIMIT: u64 = 8 * 1024 * 1024;
/// Serializes document reads and commits within the bridge.
static WRITE: Mutex<()> = Mutex::new(());

/// A text read with the storage receipt required for a later conditional write.
#[derive(Serialize)]
pub(crate) struct Snapshot {
    /// Display filename.
    pub(crate) name: String,
    /// UTF-8 content at read time.
    pub(crate) text: String,
    /// Storage version for checking an edit against the latest content.
    pub(crate) hash: String,
    /// Byte length of the content.
    pub(crate) bytes: usize,
}

/// A selected file with an editor-supported filename.
struct Document {
    /// Path resolved within the island vault or selected linked project.
    path: PathBuf,
    /// Filename carried in the document receipt.
    name: String,
}

/// The conditions under which text can be published.
#[derive(Clone, Copy)]
enum WriteMode<'request> {
    /// Create a new document only if the destination is unoccupied.
    Create,
    /// Replace an existing document after checking the caller's previously read version.
    Replace {
        /// Version supplied by the caller. The wire request can omit it.
        expected_hash: Option<&'request str>,
    },
}

impl Document {
    /// Selects a managed asset when supplied, or resolves the request within its linked project.
    ///
    /// # Errors
    /// Returns path and filename validation errors before reading any content.
    fn from_wire(root: &Path, arguments: &Value, create_parent_dirs: bool) -> Result<Self, String> {
        let path = if let Some(asset) = arguments["asset"].as_str().filter(|asset| !asset.is_empty()) {
            file_path(root, asset)?
        } else {
            project_path(root, arguments, create_parent_dirs)?
        };

        Self::from_path(path)
    }

    /// Validates the filename before allowing an editor read or write.
    ///
    /// # Errors
    /// Returns an error for an invalid filename or an extension unsupported by the text editor.
    fn from_path(path: PathBuf) -> Result<Self, String> {
        let name = leaf(&path)?;

        if !text_file(name) {
            return Err("Choose a text or source file.".into());
        }

        let name = name.to_owned();

        Ok(Self { path, name })
    }

    /// Reads the previous bytes for a snapshot or conflict check while the caller holds the document lock.
    ///
    /// # Errors
    /// Returns an error if the file is inaccessible or exceeds the editor's size limit.
    fn read_bytes(&self) -> Result<Vec<u8>, String> {
        if fs::metadata(&self.path).map_err(msg)?.len() > TEXT_LIMIT {
            return Err("Use your desktop editor for documents larger than 8 MiB.".into());
        }

        fs::read(&self.path).map_err(msg)
    }

    /// Reads the current UTF-8 text with the version required to replace it.
    ///
    /// # Errors
    /// Fails on inaccessible or oversized files, non-UTF-8 content, and binary data containing NUL bytes.
    fn read(self) -> Result<Snapshot, String> {
        let _guard = WRITE.lock().map_err(msg)?;
        let previous = self.read_bytes()?;
        let hash = blake3::hash(&previous).to_hex().to_string();
        let text = String::from_utf8(previous).map_err(|_| "This editor opens UTF-8 text.")?;

        if text.contains('\0') {
            return Err("This file appears to contain binary data.".into());
        }

        let bytes = text.len();

        Ok(Snapshot {
            name: self.name,
            text,
            hash,
            bytes,
        })
    }

    /// Stages and commits text under the document lock, following creation or replacement rules.
    ///
    /// # Errors
    /// Returns validation, editing conflict, access, or publication errors. A failed write leaves the existing file in place.
    fn write(&self, mode: WriteMode<'_>, text: Option<&str>) -> Result<Value, String> {
        let _guard = WRITE.lock().map_err(msg)?;

        let data = match mode {
            WriteMode::Create => {

                let data = document_bytes(text)?;

                save::document(&self.path, data, None)?;
                data

            }

            WriteMode::Replace { expected_hash } => {

                let previous = self.read_bytes()?;
                let data = document_bytes(text)?;
                let current_hash = blake3::hash(&previous).to_hex().to_string();

                if expected_hash != Some(current_hash.as_str()) {
                    return Err(save::CHANGED.into());
                }

                if fs::metadata(&self.path).map_err(msg)?.permissions().readonly() {
                    return Err("This file is read only.".into());
                }

                save::document(&self.path, data, Some(&previous))?;
                data

            }
        };

        Ok(json!({"hash":blake3::hash(data).to_hex().to_string(),"bytes":data.len(),"name":self.name}))
    }
}

/// Reads the replacement payload after the target has been validated and opened for editing.
///
/// # Errors
/// Returns an error for missing content or content larger than the editor's limit.
fn document_bytes(text: Option<&str>) -> Result<&[u8], String> {
    let data = text.ok_or("Empty document request.")?.as_bytes();

    if data.len() as u64 > TEXT_LIMIT {
        return Err("Use your desktop editor for documents larger than 8 MiB.".into());
    }

    Ok(data)
}

/// Reads either an island copy or a linked project document using the wire target rules.
///
/// # Errors
/// Propagates invalid targets, unsupported contents, and read failures.
pub(super) fn read_from_wire(root: &Path, arguments: &Value) -> Result<Value, String> {
    Ok(json!(Document::from_wire(root, arguments, false)?.read()?))
}

/// Writes a document using the existing wire fields for creation and replacement.
///
/// # Errors
/// Propagates invalid targets, unreviewed changes, invalid contents, and write failures.
pub(super) fn write_from_wire(root: &Path, arguments: &Value) -> Result<Value, String> {
    let create = arguments["create"] == true;

    let mode = if create {
        WriteMode::Create
    } else {
        WriteMode::Replace {
            expected_hash: arguments["hash"].as_str(),
        }
    };

    Document::from_wire(root, arguments, create)?.write(mode, arguments["text"].as_str())
}

/// Reads a managed asset directly without accepting a project path or creation flag.
///
/// # Errors
/// Propagates invalid assets, unsupported contents, and read failures.
pub(crate) fn read_managed_document(root: &Path, asset: &str) -> Result<Snapshot, String> {
    Document::from_path(file_path(root, asset)?)?.read()
}

/// Replaces the text of an existing managed asset if its version still matches.
///
/// # Errors
/// Propagates invalid assets, editing conflicts, invalid contents, and publication failures.
pub(crate) fn replace_managed_document(root: &Path, asset: &str, expected_hash: &str, text: &str) -> Result<Value, String> {
    Document::from_path(file_path(root, asset)?)?.write(
        WriteMode::Replace {
            expected_hash: Some(expected_hash),
        },
        Some(text),
    )
}

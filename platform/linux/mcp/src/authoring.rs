//! Private staging for Builder collections and user-selected plugin ZIPs.

use std::collections::HashSet;
use std::ffi::OsStr;
use std::fs::{self, DirBuilder, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};

use rustix::fs::{Mode, OFlags, open};
use serde::{Deserialize, Deserializer, Serialize};
use serde_json::{Map, Value};
use tempfile::{Builder, NamedTempFile};
use thiserror::Error;

use crate::session::{CommunicationError, Island, Reply, RequestOptions, error_reply, no_session_reply};

/// Authoring workflow included in the MCP initialization reply.
pub(crate) const INSTRUCTIONS: &str = "When asked to create a new 3D asset such as furniture or a character figure, \
    make the static GLBs and call nooken_import_collection with their local paths and names. \
    It creates a Builder collection or adds and updates selected models in it. \
    Verify with nooken_shared_objects and nooken_build_catalog, \
    then preview and place with nooken_build if requested. No game restart is needed. \
    For a playable character, follow the playable_character_guide from nooken_authoring \
    and package the animated GLB under playable_characters. \
    For new behavior, use the documented plugin API. Build a ZIP, stage it in the \
    directory from nooken_authoring, inspect and install it with nooken_install_plugin, \
    then check nooken_plugins. Plugin permissions still use the game's review.";

/// User-facing diagnostic for invalid collection slugs or repeated object slugs.
const INVALID_SLUGS: &str = "Choose a collection ID and unique object IDs with up to 20 lowercase characters.";
/// User-facing diagnostic for an unavailable or unwritable install staging file.
const PLUGIN_STAGING_FAILURE: &str = "Couldn’t stage the plugin ZIP or communicate with the island.";
/// Number of bytes in one MiB.
const BYTES_PER_MEBIBYTE: u64 = 1024 * 1024;
/// Total byte limit for a collection's model and icon files.
const MAX_COLLECTION_BYTES: usize = 24 * 1024 * 1024;

/// Collection and object IDs share the same file-safe syntax.
#[derive(Deserialize, Serialize, Debug, PartialEq, Eq, Hash)]
#[serde(try_from = "String")]
struct Slug(String);

/// A slug boundary value failed the Builder's identifier rules.
#[derive(Debug, Error)]
#[error("{INVALID_SLUGS}")]
struct InvalidSlug;

impl TryFrom<String> for Slug {
    type Error = InvalidSlug;

    /// Checks the first character, allowed ASCII bytes, and the 20-byte limit.
    ///
    /// # Errors
    /// Returns [`InvalidSlug`] if the value violates the syntax.
    fn try_from(value: String) -> Result<Self, Self::Error> {
        let bytes = value.as_bytes();
        if bytes.len() <= 20
            && let Some((first, rest)) = bytes.split_first()
            && first.is_ascii_lowercase()
            && rest
                .iter()
                .all(|byte| byte.is_ascii_lowercase() || byte.is_ascii_digit() || matches!(byte, b'-' | b'_'))
        {
            return Ok(Self(value));
        }
        Err(InvalidSlug)
    }
}

/// Shared Objects accepts static models and static character figures.
#[derive(Deserialize, Serialize, Default)]
#[serde(rename_all = "lowercase")]
enum ModelKind {
    /// Default Builder object.
    #[default]
    Model,
    /// Static figure that uses the character category.
    Character,
}

/// Schema-checked collection arguments, with valid slugs and distinct object IDs.
#[derive(Deserialize)]
struct CollectionImport {
    /// Folder name and stable ID for an existing or new collection.
    collection: Slug,
    /// Builder section label.
    name: String,
    /// Local models in caller order.
    #[serde(deserialize_with = "deserialize_unique_models")]
    objects: Vec<ModelImport>,
}

/// Model and optional icon inputs referring to local files.
#[derive(Deserialize)]
struct ModelImport {
    /// Stable object ID unique within the collection.
    id: Slug,
    /// Builder label.
    name: String,
    /// Local GLB input to verify when opening it.
    glb_path: PathBuf,
    /// Optional local PNG input to verify when opening it.
    icon_path: Option<PathBuf>,
    /// Model kind serialized by the game under `type`.
    #[serde(rename = "type", default)]
    kind: ModelKind,
}

/// Reads model entries and checks uniqueness before any files are staged.
///
/// # Errors
/// Returns the deserializer's error for an invalid model or a repeated object ID.
fn deserialize_unique_models<'input, Reader: Deserializer<'input>>(deserializer: Reader) -> Result<Vec<ModelImport>, Reader::Error> {
    let objects = Vec::<ModelImport>::deserialize(deserializer)?;
    let mut slugs = HashSet::new();
    if objects.iter().all(|object| slugs.insert(&object.id)) {
        Ok(objects)
    } else {
        Err(serde::de::Error::custom(InvalidSlug))
    }
}

/// Types and size ceilings for local files accepted by this adapter.
#[derive(Clone, Copy, Debug)]
enum AssetKind {
    /// A self-contained model staged for Builder validation.
    Model,
    /// A separate Builder icon.
    Icon,
    /// An add-on ZIP staged for the game's review.
    Plugin,
}

impl AssetKind {
    /// Returns the required suffix, excluding its leading dot.
    const fn extension(self) -> &'static str {
        match self {
            Self::Model => "glb",
            Self::Icon => "png",
            Self::Plugin => "zip",
        }
    }

    /// Returns the byte ceiling for one file of this kind.
    const fn byte_limit(self) -> u64 {
        let mebibytes = match self {
            Self::Model => 8,
            Self::Icon => 1,
            Self::Plugin => 16,
        };
        mebibytes * BYTES_PER_MEBIBYTE
    }

    /// Opens a local asset with the expected extension and reads bounded regular file data.
    ///
    /// # Errors
    /// Rejects relative or wrongly named files, symlinks, non-regular files, empty or oversized data, and read failures.
    fn read(self, path: &Path) -> Result<Vec<u8>, TransferError> {
        if !path.is_absolute()
            || !path
                .extension()
                .is_some_and(|extension| extension.eq_ignore_ascii_case(self.extension()))
        {
            return Err(TransferError::InvalidPath(self));
        }
        let unreadable = |_| TransferError::UnreadableAsset(self);
        let file = open(
            path,
            OFlags::RDONLY | OFlags::NOFOLLOW | OFlags::NONBLOCK | OFlags::CLOEXEC,
            Mode::empty(),
        )
        .map(File::from)
        .map_err(|_| TransferError::UnreadableAsset(self))?;
        let metadata = file.metadata().map_err(unreadable)?;
        let limit = self.byte_limit();
        if !metadata.is_file() || !(1..=limit).contains(&metadata.len()) {
            return Err(TransferError::UnreadableAsset(self));
        }
        let mut contents = Vec::new();
        file.take(limit + 1).read_to_end(&mut contents).map_err(unreadable)?;
        if !(1..=limit).contains(&(contents.len() as u64)) {
            return Err(TransferError::UnreadableAsset(self));
        }
        Ok(contents)
    }
}

/// Failures discovered at file-system or byte-limit boundaries.
#[derive(Debug, Error)]
enum TransferError {
    /// The local path must have the correct suffix and be absolute.
    #[error("Supply an absolute path to a .{} file.", .0.extension())]
    InvalidPath(AssetKind),
    /// An input file could not be read safely within its per-file limit.
    #[error("Choose a regular, readable .{} file of at most {} MiB.", .0.extension(), .0.byte_limit() / BYTES_PER_MEBIBYTE)]
    UnreadableAsset(AssetKind),
    /// The combined asset bytes exceed the collection cap.
    #[error("A collection can reference at most 24 MiB of model and icon data.")]
    CollectionTooLarge,
    /// A private staging file or directory could not be produced.
    #[error("Could not stage the model files in the game profile.")]
    CollectionStaging(#[from] io::Error),
}

/// Path and unique file prefix reserved in the active Shared Objects directory.
struct CollectionStage {
    /// Private directory cleaned up once the island replies or a transfer fails.
    directory: PathBuf,
    /// ASCII basename of staged assets without the leading dot of the ticket.
    asset_prefix: String,
}

impl CollectionStage {
    /// Creates a private directory with a ticket matching the game's eight-character suffix rule.
    ///
    /// # Errors
    /// Returns a file system error if staging cannot be reserved.
    fn create(parent: &Path) -> io::Result<Self> {
        let mut builder = DirBuilder::new();
        builder.mode(0o700);
        for _ in 0..8 {
            let mut random = [0; 4];
            getrandom::fill(&mut random).map_err(io::Error::other)?;
            let random_prefix = u32::from_ne_bytes(random);
            let asset_prefix = format!("mcp-{random_prefix:08x}");
            let directory = parent.join(format!(".{asset_prefix}"));
            match builder.create(&directory) {
                Ok(()) => return Ok(Self { directory, asset_prefix }),
                Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {}
                Err(error) => return Err(error),
            }
        }
        Err(io::ErrorKind::AlreadyExists.into())
    }

    /// Returns the private basename the game uses to find the staged manifest.
    fn ticket(&self) -> String {
        format!(".{}", self.asset_prefix)
    }

    /// Copies one validated input to a unique basename for the manifest and counts its bytes.
    ///
    /// # Errors
    /// Returns a transfer error if the asset cannot be read or written, or if the collection cap is reached.
    fn copy_asset(&self, index: usize, path: &Path, kind: AssetKind, total_bytes: &mut usize) -> Result<String, TransferError> {
        let contents = kind.read(path)?;
        *total_bytes += contents.len();
        if *total_bytes > MAX_COLLECTION_BYTES {
            return Err(TransferError::CollectionTooLarge);
        }
        let filename = format!("{}-{index}.{}", self.asset_prefix, kind.extension());
        self.create_file(&filename)?.write_all(&contents)?;
        Ok(filename)
    }

    /// Opens a new owner-only file in the private staging directory.
    ///
    /// # Errors
    /// Returns a file system error if the file cannot be exclusively created.
    fn create_file(&self, filename: &str) -> io::Result<File> {
        OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(self.directory.join(filename))
    }
}

impl Drop for CollectionStage {
    /// Discards the private staging directory when its transaction ends.
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.directory);
    }
}

/// Wire layout of `collection.json`, with local paths replaced by staged basenames.
#[derive(Serialize)]
struct CollectionManifest<'input> {
    /// Shared Objects manifest format version.
    api: u8,
    /// Stable identifier for the collection folder.
    id: &'input Slug,
    /// Display name for the collection.
    name: &'input str,
    /// Object descriptions in the input order.
    objects: Vec<StagedModel<'input>>,
}

/// A staged model has a GLB basename and optionally an icon basename.
#[derive(Serialize)]
struct StagedModel<'input> {
    /// Stable object ID within the collection.
    id: &'input Slug,
    /// Builder display label.
    name: &'input str,
    /// Kind written under the manifest's `type` field.
    #[serde(rename = "type")]
    kind: &'input ModelKind,
    /// Required GLB basename.
    asset: String,
    /// Optional icon basename, omitted when no icon was supplied.
    #[serde(skip_serializing_if = "Option::is_none")]
    icon: Option<String>,
}

impl CollectionImport {
    /// Populates private staging and writes the manifest after all referenced files exist.
    ///
    /// # Errors
    /// Returns a transfer error for invalid files, size limits, or file system failures.
    fn stage(&self, staging: &CollectionStage) -> Result<(), TransferError> {
        let mut objects = Vec::with_capacity(self.objects.len());
        let mut total_bytes = 0;
        for (index, model) in self.objects.iter().enumerate() {
            let asset = staging.copy_asset(index, &model.glb_path, AssetKind::Model, &mut total_bytes)?;
            let icon = model
                .icon_path
                .as_deref()
                .map(|path| staging.copy_asset(index, path, AssetKind::Icon, &mut total_bytes))
                .transpose()?;
            objects.push(StagedModel {
                id: &model.id,
                name: &model.name,
                kind: &model.kind,
                asset,
                icon,
            });
        }
        let manifest = CollectionManifest {
            api: 1,
            id: &self.collection,
            name: &self.name,
            objects,
        };
        serde_json::to_writer(staging.create_file("collection.json")?, &manifest).map_err(io::Error::other)?;
        Ok(())
    }
}

/// Finds an existing absolute directory in the game's authoring reply.
fn profile_directory<'profile>(profile: &'profile Reply, key: &str) -> Option<&'profile Path> {
    let path = Path::new(profile.get(key)?.get("directory")?.as_str()?);
    (path.is_absolute() && path.is_dir()).then_some(path)
}

/// Validates schema-checked arguments, stages a collection, and asks the game to publish it.
///
/// The game validates the assets and handles collection updates and placement rules. Invalid inputs and staging faults return a tool error.
///
/// # Errors
/// Returns a communication error if authoring discovery or publication could not exchange replies with the island.
pub(crate) fn import_collection(island: Option<&Island>, arguments: Map<String, Value>) -> Result<Reply, CommunicationError> {
    let Ok(import) = serde_json::from_value::<CollectionImport>(Value::Object(arguments)) else {
        return Ok(error_reply(INVALID_SLUGS));
    };
    let Some(island) = island else {
        return Ok(no_session_reply());
    };
    let profile = island.submit("nooken_authoring", &Map::new())?;
    if profile.contains_key("error") {
        return Ok(profile);
    }
    let Some(directory) = profile_directory(&profile, "shared_objects") else {
        return Ok(error_reply("The game’s Shared Objects directory is unavailable."));
    };
    let staging = match CollectionStage::create(directory) {
        Ok(staging) => staging,
        Err(error) => return Ok(error_reply(&TransferError::from(error).to_string())),
    };
    if let Err(error) = import.stage(&staging) {
        return Ok(error_reply(&error.to_string()));
    }
    let arguments = Map::from_iter([
        ("collection".to_owned(), Value::String(import.collection.0)),
        ("ticket".to_owned(), Value::String(staging.ticket())),
    ]);
    island.submit_with("nooken_import_collection", &arguments, RequestOptions::ASSET_IMPORT)
}

/// Writes a ZIP to an owner-only Incoming file that is removed after the last request.
///
/// # Errors
/// Returns a file system error if the temporary file cannot be created or written.
fn stage_plugin(directory: &Path, package: &[u8]) -> io::Result<NamedTempFile> {
    let mut staged = Builder::new()
        .prefix("nooken-install-")
        .suffix(".zip")
        .permissions(fs::Permissions::from_mode(0o600))
        .tempfile_in(directory)?;
    staged.write_all(package)?;
    Ok(staged)
}

/// Installs a user-selected ZIP through the game's inspection and review workflow.
///
/// Accepts paths relative to the invoking CLI's directory. Preserves existing versions and leaves new packages for review in Settings.
///
/// # Errors
/// Returns a communication error if an authoring, inspection, or installation reply could not be exchanged with the island.
pub(crate) fn install_plugin(island: Option<&Island>, path: &Path) -> Result<Reply, CommunicationError> {
    let Ok(path) = std::path::absolute(path) else {
        return Ok(error_reply(PLUGIN_STAGING_FAILURE));
    };
    let package = match AssetKind::Plugin.read(&path) {
        Ok(package) => package,
        Err(error) => return Ok(error_reply(&error.to_string())),
    };
    let Some(island) = island else {
        return Ok(no_session_reply());
    };
    let profile = island.submit("nooken_authoring", &Map::new())?;
    if profile.contains_key("error") {
        return Ok(profile);
    }
    let Some(directory) = profile_directory(&profile, "plugins") else {
        return Ok(error_reply("The game’s plugin staging directory is unavailable."));
    };
    let Ok(staged) = stage_plugin(directory, &package) else {
        return Ok(error_reply(PLUGIN_STAGING_FAILURE));
    };
    let Some(filename) = staged.path().file_name().and_then(OsStr::to_str) else {
        return Ok(error_reply(PLUGIN_STAGING_FAILURE));
    };
    let mut arguments = Map::from_iter([("filename".to_owned(), Value::from(filename))]);
    let mut preview = island.submit("nooken_install_plugin", &arguments)?;
    if preview.contains_key("error") {
        return Ok(preview);
    }
    let (Some(digest), Some(installed_digest)) = (
        preview.get("digest").and_then(Value::as_str),
        preview.get("installed_digest").and_then(Value::as_str),
    ) else {
        return Err(CommunicationError::InvalidReply("Plugin inspection is missing its digests"));
    };
    if installed_digest == digest {
        preview.insert("message".to_owned(), Value::from("This version is already installed."));
        return Ok(preview);
    }
    if !installed_digest.is_empty() {
        return Ok(error_reply(
            "A different version is installed. Open Settings → Integrations → Plugins to update it.",
        ));
    }
    arguments.insert("digest".to_owned(), Value::from(digest));
    arguments.insert("enable".to_owned(), Value::Bool(false));
    let mut result = island.submit("nooken_install_plugin", &arguments)?;
    if !result.contains_key("error") {
        result.insert(
            "message".to_owned(),
            Value::from("Review and enable the plugin in Settings → Integrations → Plugins."),
        );
    }
    Ok(result)
}

/// Regressions at the local-file and manifest boundaries.
#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    /// The same slug parser protects both manifest IDs and directory names.
    #[test]
    fn slug_rejects_paths_uppercase_and_non_ascii() {
        for invalid in ["", "../shape", "Bench", "2bench", "hélice", "abcdefghijklmnopqrstu"] {
            assert!(serde_json::from_value::<Slug>(json!(invalid)).is_err(), "accepted {invalid:?}");
        }
        assert_eq!(serde_json::from_value::<Slug>(json!("a-b_4")).unwrap(), Slug(String::from("a-b_4")));
    }

    /// A repeated object ID cannot create a collection staging transaction.
    #[test]
    fn collection_import_rejects_duplicate_model_ids() {
        let arguments = json!({"collection": "harbor", "name": "Harbor", "objects": [
            {"id": "bench", "name": "Bench", "glb_path": "/tmp/first.glb"},
            {"id": "bench", "name": "Another bench", "glb_path": "/tmp/second.glb"}
        ]});
        assert!(serde_json::from_value::<CollectionImport>(arguments).is_err());
    }

    /// A matching suffix does not allow opening a final-component symlink.
    #[test]
    fn asset_read_refuses_symlinks() {
        let directory = tempfile::tempdir().unwrap();
        let source = directory.path().join("asset.glb");
        let link = directory.path().join("alias.glb");
        fs::write(&source, b"glb").unwrap();
        std::os::unix::fs::symlink(source, &link).unwrap();
        assert!(matches!(
            AssetKind::Model.read(&link),
            Err(TransferError::UnreadableAsset(AssetKind::Model))
        ));
    }

    /// An oversized asset is rejected even when its storage allocation is sparse.
    #[test]
    fn asset_read_rejects_a_file_above_its_kind_limit() {
        let directory = tempfile::tempdir().unwrap();
        let icon = directory.path().join("icon.png");
        File::create(&icon).unwrap().set_len(AssetKind::Icon.byte_limit() + 1).unwrap();
        assert!(matches!(
            AssetKind::Icon.read(&icon),
            Err(TransferError::UnreadableAsset(AssetKind::Icon))
        ));
    }

    /// The CLI diagnoses an invalid path before reporting island availability.
    #[test]
    fn install_plugin_reports_bad_extension_even_offline() {
        let reply = install_plugin(None, Path::new("not-a-zip.txt")).unwrap();
        assert_eq!(reply.get("error"), Some(&Value::from("Supply an absolute path to a .zip file.")));
    }

    /// A CLI-supplied package stays private and exists only for its install attempt.
    #[test]
    fn plugin_stage_keeps_private_zip_until_dropped() {
        let directory = tempfile::tempdir().unwrap();
        let staged = stage_plugin(directory.path(), b"example zip").unwrap();
        let filename = staged.path().file_name().unwrap().to_str().unwrap();
        let path = staged.path().to_owned();
        assert!(filename.starts_with("nooken-install-"));
        assert_eq!(path.extension(), Some(OsStr::new("zip")));
        assert_eq!(fs::metadata(&path).unwrap().permissions().mode() & 0o777, 0o600);
        assert_eq!(fs::read(&path).unwrap(), b"example zip");
        drop(staged);
        assert!(!path.exists());
    }

    /// Private staging writes game-compatible names and omits an absent icon.
    #[test]
    fn staged_collection_manifest_refers_to_private_assets() {
        let directory = tempfile::tempdir().unwrap();
        let model = directory.path().join("bench.GLB");
        fs::write(&model, b"example glb").unwrap();
        let arguments = json!({"collection": "harbor", "name": "Harbor", "objects": [
            {"id": "bench", "name": "Bench", "glb_path": &model}
        ]});
        let import = serde_json::from_value::<CollectionImport>(arguments).unwrap();
        let staging = CollectionStage::create(directory.path()).unwrap();
        import.stage(&staging).unwrap();
        let ticket = staging.ticket();
        let token = ticket.strip_prefix(".mcp-").unwrap();
        assert_eq!(token.len(), 8);
        assert!(token.bytes().all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte)));
        assert_eq!(fs::metadata(&staging.directory).unwrap().permissions().mode() & 0o777, 0o700);
        let manifest: Value = serde_json::from_reader(File::open(staging.directory.join("collection.json")).unwrap()).unwrap();
        let filename = format!("mcp-{token}-0.glb");
        assert_eq!(
            manifest,
            json!({"api": 1, "id": "harbor", "name": "Harbor", "objects": [
                {"id": "bench", "name": "Bench", "type": "model", "asset": filename}
            ]})
        );
        assert_eq!(fs::read(staging.directory.join(filename)).unwrap(), b"example glb");
        drop(staging);
        assert!(!directory.path().join(ticket).exists());
    }
}

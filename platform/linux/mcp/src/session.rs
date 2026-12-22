//! Discovery and atomic request/reply exchange for the private Linux island inbox.

use std::env;
use std::fs::File;
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::thread;
use std::time::{Duration, Instant, SystemTime, SystemTimeError, UNIX_EPOCH};

use rustix::fd::OwnedFd;
use rustix::fs::{AtFlags, Dir, FileType, Mode, OFlags, fstat, open, openat, renameat, unlinkat};
use rustix::io::Errno;
use rustix::process::{Pid, Uid, getuid, test_kill_process};
use serde::Serialize;
use serde::de::DeserializeOwned;
use serde_json::{Map, Value};
use thiserror::Error;

/// A game response always has an object at its root.
pub(crate) type Reply = Map<String, Value>;

/// Timing and size limits shared with the Godot inbox.
const REQUEST_LIFETIME: Duration = Duration::from_secs(3);
/// Frequency for checking the response file after publication.
const REPLY_INTERVAL: Duration = Duration::from_millis(25);
/// Largest response that the adapter reads from the game, in bytes.
const REPLY_LIMIT: u64 = 1024 * 1024;
/// Largest plugin state snapshot that the adapter reads, in bytes.
const PLUGINS_LIMIT: u64 = 4096;
/// Exact permissions required on both the runtime directory and the game inbox.
const PRIVATE_DIRECTORY_MODE: Mode = Mode::RWXU;

/// Named allowances for the different request classes supported by the game.
#[derive(Clone, Copy)]
pub(crate) struct RequestOptions {
    /// Maximum JSON message size in bytes, including the envelope.
    limit: usize,
    /// How long to wait for the response after publishing the request.
    wait: Duration,
}

impl RequestOptions {
    /// Ordinary control and inspection calls.
    const STANDARD: Self = Self {
        limit: 2048,
        wait: Duration::from_millis(3500),
    };
    /// The game can spend longer validating and importing staged models.
    pub(crate) const ASSET_IMPORT: Self = Self {
        wait: Duration::from_secs(20),
        ..Self::STANDARD
    };
    /// Material recipes and artwork chunks carry more data than a control call.
    pub(crate) const MEETING_MATERIAL: Self = Self {
        limit: 128 * 1024,
        ..Self::STANDARD
    };
}

/// Failures in the OS or inbox data while exchanging a request with the game.
#[derive(Debug, Error)]
pub(crate) enum CommunicationError {
    /// An inbox directory or file operation failed.
    #[error(transparent)]
    Filesystem(#[from] io::Error),
    /// An operation relative to the pinned inbox directory failed.
    #[error(transparent)]
    Inbox(#[from] Errno),
    /// A request or response could not be represented as JSON.
    #[error(transparent)]
    Json(#[from] serde_json::Error),
    /// The system clock cannot represent an inbox expiry timestamp.
    #[error(transparent)]
    Clock(#[from] SystemTimeError),
    /// The game wrote a response above the permitted byte limit.
    #[error("Island response exceeds the inbox limit")]
    ResponseTooLarge,
    /// A plugin reply omitted information needed to finish a multi-step operation.
    #[error("Invalid island response: {0}")]
    InvalidReply(&'static str),
}

/// The wire envelope written to the game inbox.
#[derive(Serialize)]
struct Message<'request> {
    /// Tool name recognized by the game.
    name: &'request str,
    /// Validated arguments and any internal fields attached by the adapter.
    arguments: &'request Map<String, Value>,
    /// Unix timestamp after which the game must ignore this request.
    expiry: f64,
}

/// The only live, private island inbox in the configured runtime directory.
///
/// The directory stays pinned to the same session for a multi-step call.
pub(crate) struct Island {
    /// Directory descriptor used for all inbox reads and writes.
    directory: OwnedFd,
}

impl Island {
    /// Find exactly one live, same-user inbox in the client's runtime directory.
    pub(crate) fn discover() -> Option<Self> {
        let owner = getuid();
        let runtime = runtime_directory(env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from), owner);
        Self::discover_in(&runtime, owner)
    }

    /// Discover an inbox under an absolute 0700 runtime root owned by `owner`.
    fn discover_in(runtime: &Path, owner: Uid) -> Option<Self> {
        if !runtime.is_absolute() {
            return None;
        }
        let flags = OFlags::RDONLY | OFlags::DIRECTORY | OFlags::NOFOLLOW | OFlags::CLOEXEC;
        let root = open(runtime, flags, Mode::empty()).ok()?;
        if !private_directory(&root, owner) {
            return None;
        }
        let mut active = None;
        for entry in Dir::read_from(&root).ok()? {
            let entry = entry.ok()?;
            let Some(process) = entry.file_name().to_str().ok().and_then(session_process) else {
                continue;
            };
            let Ok(directory) = openat(&root, entry.file_name(), flags, Mode::empty()) else {
                continue;
            };
            if !private_directory(&directory, owner) || test_kill_process(process).is_err() {
                continue;
            }
            if active.is_some() {
                return None;
            }
            active = Some(Self { directory });
        }
        active
    }

    /// Read an enabled bundled plugin from the game's current snapshot.
    pub(crate) fn plugin_enabled(&self, identifier: &str) -> bool {
        read_json::<Vec<Value>>(&self.directory, "plugins.json", PLUGINS_LIMIT)
            .is_ok_and(|snapshot| snapshot.is_some_and(|plugins| plugins.iter().any(|plugin| plugin.as_str() == Some(identifier))))
    }

    /// Submit a normal control call and wait for the game to respond.
    ///
    /// # Errors
    /// Returns an error when the exchange fails in the filesystem, clock, or JSON layer.
    pub(crate) fn submit(&self, tool: &str, arguments: &Map<String, Value>) -> Result<Reply, CommunicationError> {
        self.submit_with(tool, arguments, RequestOptions::STANDARD)
    }

    /// Submit a call with the limits appropriate for its payload and processing time.
    ///
    /// # Errors
    /// Returns an error when the exchange fails in the filesystem, clock, or JSON layer.
    pub(crate) fn submit_with(
        &self,
        tool: &str,
        arguments: &Map<String, Value>,
        options: RequestOptions,
    ) -> Result<Reply, CommunicationError> {
        let expiry = (SystemTime::now().duration_since(UNIX_EPOCH)? + REQUEST_LIFETIME).as_secs_f64();
        let message = serde_json::to_vec(&Message {
            name: tool,
            arguments,
            expiry,
        })?;
        if message.len() > options.limit {
            return Ok(error_reply("Request is too large for the island inbox."));
        }
        let files = RequestFiles::publish(&self.directory, &message)?;
        let deadline = Instant::now() + options.wait;
        while Instant::now() < deadline {
            if let Some(reply) = read_json(&self.directory, &files.result, REPLY_LIMIT)? {
                return Ok(reply);
            }
            thread::sleep(REPLY_INTERVAL);
        }
        Ok(error_reply("Island did not reply. Inspect the scene before retrying."))
    }
}

/// Use the standard same-user runtime path only when no override was provided.
fn runtime_directory(configured: Option<PathBuf>, owner: Uid) -> PathBuf {
    configured.unwrap_or_else(|| Path::new("/run/user").join(owner.as_raw().to_string()))
}

/// Verify mode and ownership on an already opened directory.
fn private_directory(directory: &OwnedFd, owner: Uid) -> bool {
    fstat(directory)
        .is_ok_and(|status| Uid::from_raw(status.st_uid) == owner && Mode::from_raw_mode(status.st_mode) == PRIVATE_DIRECTORY_MODE)
}

/// Extract the process ID from an inbox directory name with the expected nonce length.
fn session_process(folder: &str) -> Option<Pid> {
    let (process, nonce) = folder.strip_prefix("puffin-mcp-")?.split_once('-')?;
    if !process.bytes().all(|digit| digit.is_ascii_digit()) || nonce.chars().count() != 32 || nonce.contains('-') {
        return None;
    }
    process.parse().ok().and_then(Pid::from_raw)
}

/// Read up to `limit` bytes of JSON from a regular file without following a symlink.
///
/// # Errors
/// Returns an error for read failures, oversized files, and malformed JSON.
fn read_json<Data: DeserializeOwned>(directory: &OwnedFd, name: &str, limit: u64) -> Result<Option<Data>, CommunicationError> {
    let descriptor = match openat(
        directory,
        name,
        OFlags::RDONLY | OFlags::NOFOLLOW | OFlags::NONBLOCK | OFlags::CLOEXEC,
        Mode::empty(),
    ) {
        Ok(descriptor) => descriptor,
        Err(Errno::NOENT | Errno::LOOP) => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    if FileType::from_raw_mode(fstat(&descriptor)?.st_mode) != FileType::RegularFile {
        return Ok(None);
    }
    let mut contents = Vec::new();
    File::from(descriptor).take(limit + 1).read_to_end(&mut contents)?;
    if contents.len() as u64 > limit {
        return Err(CommunicationError::ResponseTooLarge);
    }
    Ok(Some(serde_json::from_slice(&contents)?))
}

/// A unique set of files owned by one request and cleaned up when the exchange ends.
struct RequestFiles<'directory> {
    /// Inbox containing the request and response files.
    directory: &'directory OwnedFd,
    /// Name of the exclusive temporary file used before publication.
    staged: String,
    /// Name read by the game after atomic publication.
    request: String,
    /// Name used by the game to write its reply.
    result: String,
}

impl<'directory> RequestFiles<'directory> {
    /// Write an exclusive private file and expose it to the game in one rename.
    ///
    /// # Errors
    /// Returns an error if the file cannot be created, written or renamed.
    fn publish(directory: &'directory OwnedFd, message: &[u8]) -> Result<Self, CommunicationError> {
        let mut random = [0; 16];
        getrandom::fill(&mut random).map_err(io::Error::other)?;
        let key = format!("{:032x}", u128::from_ne_bytes(random));
        let staged = format!("{key}.tmp");
        let descriptor = openat(
            directory,
            staged.as_str(),
            OFlags::WRONLY | OFlags::CREATE | OFlags::EXCL | OFlags::CLOEXEC,
            Mode::RUSR | Mode::WUSR,
        )?;
        let files = Self {
            directory,
            staged,
            request: format!("{key}.req"),
            result: format!("{key}.res"),
        };
        File::from(descriptor).write_all(message)?;
        renameat(directory, files.staged.as_str(), directory, files.request.as_str())?;
        Ok(files)
    }
}

impl Drop for RequestFiles<'_> {
    /// Remove leftover request and reply files even when a wait or read fails.
    fn drop(&mut self) {
        for name in [&self.staged, &self.request, &self.result] {
            let _ = unlinkat(self.directory, name.as_str(), AtFlags::empty());
        }
    }
}

/// Produce the game-compatible error payload used by tools and command-line calls.
pub(crate) fn error_reply(message: &str) -> Reply {
    Map::from_iter([(String::from("error"), Value::from(message))])
}

/// Explain the live-game prerequisite when there is no unique private inbox.
pub(crate) fn no_session_reply() -> Reply {
    error_reply("Open one Linux Puffin Bay session with agent tools enabled (game.session.agent_tools_enabled in game.toml).")
}

#[cfg(test)]
mod tests {
    //! Tests for discovery and atomic inbox exchange in disposable directories.

    use std::fs::{self, Permissions};
    use std::os::unix::fs::{PermissionsExt, symlink};
    use std::process;

    use super::*;

    /// Create a drop-cleaned runtime with the exact mode required by discovery.
    fn runtime() -> tempfile::TempDir {
        tempfile::Builder::new()
            .permissions(Permissions::from_mode(0o700))
            .tempdir()
            .unwrap()
    }

    /// Create an inbox for the live test process under an isolated runtime.
    fn live_inbox(runtime: &Path, nonce: char) -> PathBuf {
        let nonce = nonce.to_string().repeat(32);
        let inbox = runtime.join(format!("puffin-mcp-{}-{nonce}", process::id()));
        fs::create_dir(&inbox).unwrap();
        fs::set_permissions(&inbox, Permissions::from_mode(0o700)).unwrap();
        inbox
    }

    /// The standard runtime is used only when the override is absent.
    #[test]
    fn runtime_directory_preserves_explicit_invalid_overrides() {
        let owner = Uid::from_raw(1000);
        assert_eq!(runtime_directory(None, owner), Path::new("/run/user/1000"));
        for path in [PathBuf::new(), PathBuf::from("relative"), PathBuf::from("/tmp/custom")] {
            assert_eq!(runtime_directory(Some(path.clone()), owner), path);
        }
    }

    /// Discovery refuses to choose between two private active inboxes.
    #[test]
    fn discover_rejects_ambiguous_sessions() {
        let runtime = runtime();
        live_inbox(runtime.path(), 'a');
        assert!(Island::discover_in(runtime.path(), getuid()).is_some());
        live_inbox(runtime.path(), 'b');
        assert!(Island::discover_in(runtime.path(), getuid()).is_none());
    }

    /// Discovery stops at a symlink or an inbox that is readable by other users.
    #[test]
    fn discover_requires_private_directories() {
        let runtime = runtime();
        let inbox = live_inbox(runtime.path(), 'a');
        let misplaced = runtime.path().join("unrelated");
        fs::rename(&inbox, &misplaced).unwrap();
        symlink(&misplaced, &inbox).unwrap();
        assert!(Island::discover_in(runtime.path(), getuid()).is_none());
        fs::remove_file(&inbox).unwrap();
        fs::rename(misplaced, &inbox).unwrap();
        fs::set_permissions(inbox, Permissions::from_mode(0o755)).unwrap();
        assert!(Island::discover_in(runtime.path(), getuid()).is_none());
    }

    /// The request guard removes its files after an exchange.
    #[test]
    fn publish_renames_a_private_file_and_cleans_up() {
        let runtime = runtime();
        let inbox = live_inbox(runtime.path(), 'a');
        let island = Island::discover_in(runtime.path(), getuid()).unwrap();
        {
            let request = RequestFiles::publish(&island.directory, b"{}").unwrap();
            assert!(!inbox.join(&request.staged).exists());
            let published = inbox.join(&request.request);
            assert_eq!(fs::read(&published).unwrap(), b"{}");
            assert_eq!(fs::metadata(&published).unwrap().permissions().mode() & 0o777, 0o600);
            fs::write(inbox.join(&request.result), b"{}").unwrap();
        }
        assert!(fs::read_dir(inbox).unwrap().next().is_none());
    }

    /// Plugin state is read from the live inbox and a symlink cannot enable a tool.
    #[test]
    fn plugin_snapshot_requires_a_regular_local_file() {
        let runtime = runtime();
        let inbox = live_inbox(runtime.path(), 'a');
        let island = Island::discover_in(runtime.path(), getuid()).unwrap();
        let plugin = "puffin.meetings";
        let snapshot = inbox.join("plugins.json");
        let unrelated = runtime.path().join("unrelated.json");
        fs::write(&unrelated, br#"["puffin.meetings"]"#).unwrap();
        symlink(&unrelated, &snapshot).unwrap();
        assert!(!island.plugin_enabled(plugin));
        fs::remove_file(&snapshot).unwrap();
        fs::rename(unrelated, snapshot).unwrap();
        assert!(island.plugin_enabled(plugin));
    }
}

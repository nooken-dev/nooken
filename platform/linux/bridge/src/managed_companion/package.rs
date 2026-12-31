//! Download and materialize only compiled-in companion releases.
use crate::jobs::Context;
use ring::digest::{SHA256, digest};

use rustix::{
    fd::{AsFd, AsRawFd, OwnedFd},
    fs::{MemfdFlags, Mode, OFlags, SealFlags, fchmod, fcntl_add_seals, memfd_create, mkdirat, open, openat},
    io::Errno,
    process::geteuid,
};

use serde_json::json;

use std::{
    fs::File,
    io::{Read, Write},
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
    time::Duration,
};

use url::Url;

#[cfg(test)]
#[path = "package_tests.rs"]
mod tests;

const STORE: &str = ".managed-companions";
const EXECUTABLE: &str = "companion";
const DIRECTORY_FLAGS: OFlags = OFlags::RDONLY
    .union(OFlags::DIRECTORY)
    .union(OFlags::NOFOLLOW)
    .union(OFlags::CLOEXEC);
const DIRECTORY_MODE: Mode = Mode::from_bits_truncate(0o700);
const FILE_MODE: u32 = 0o600;
const STORAGE_ERROR: &str = "Could not access the profile's private companion files.";
const DOWNLOAD_ERROR: &str = "Could not download the verified Snapmaker U1 companion.";
const VERIFY_ERROR: &str = "The Snapmaker U1 companion failed verification.";
const CANCELLED: &str = "The companion download was canceled.";

/// Immutable bytes validated against the exact release's size, ELF header, and digest.
pub(super) struct VerifiedExecutable(Vec<u8>);

/// Release metadata compiled into the host. Only the reviewed ZIP can authorize its native asset.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Release {
    companion_id: &'static str,
    plugin_id: &'static str,
    display_name: &'static str,
    version: &'static str,
    package_sha256: &'static str,
    asset_url: &'static str,
    asset_sha256: &'static str,
    asset_size: usize,
}

const SNAPMAKER: Release = Release {
    companion_id: "snapmaker-u1",
    plugin_id: "milewski.nooken-snapmaker-u1-plugin",
    display_name: "Snapmaker U1 companion",
    version: "1.2.1",
    package_sha256: "f77a5f611e1127bb73d146db1b47ea3ef00059c64f7a2bbba68b449dbc9e688b",
    asset_url: "https://github.com/milewski/nooken-snapmaker-u1-plugin/releases/download/v1.2.1/snapmaker-u1-companion-linux-x86_64",
    asset_sha256: "9881070e3ca161a4be1a8a681b3d7ebd86a1c0f636e1444cd50740d3ad897b2e",
    asset_size: 5_079_664,
};

const SNAPMAKER_LIVE: Release = Release {
    version: "1.2.2",
    package_sha256: "16dd52028c1b8e43b2ec4851c553179bd98d652a1e28f24d29c65c8b73a74842",
    asset_url: "https://github.com/milewski/nooken-snapmaker-u1-plugin/releases/download/v1.2.2/snapmaker-u1-companion-linux-x86_64",
    asset_sha256: "f061c45c015115185e36732c8ed879fc51de95a85bd25d03e9b03626c5ff89d1",
    asset_size: 5_124_968,
    ..SNAPMAKER
};

const RELEASES: &[Release] = &[SNAPMAKER, SNAPMAKER_LIVE];

impl Release {
    /// Looks up a curated companion and plugin identity pair.
    pub(super) fn for_plugin(companion_id: &str, plugin_id: &str) -> Option<Self> {
        RELEASES
            .iter()
            .copied()
            .find(|release| release.plugin_id == plugin_id && release.companion_id == companion_id)
    }

    /// Looks up the owned companion slot by the reviewed plugin's identity.
    pub(super) fn for_plugin_id(plugin_id: &str) -> Option<Self> {
        RELEASES.iter().copied().find(|release| release.plugin_id == plugin_id)
    }

    /// Selects the release authorized to provision and start for the exact reviewed ZIP digest.
    ///
    /// # Errors
    /// Rejects unsupported identities and any digest other than the published ZIP digest.
    pub(super) fn authorized(companion_id: &str, plugin_id: &str, package_sha256: &str) -> Result<Self, String> {
        RELEASES
            .iter()
            .copied()
            .find(|release| {
                release.plugin_id == plugin_id && release.companion_id == companion_id && release.package_sha256 == package_sha256
            })
            .ok_or_else(|| "This plugin package is not approved to install the managed companion.".into())
    }

    /// Wire identity the child reports in readiness responses.
    pub(super) fn companion_id(self) -> &'static str {
        self.companion_id
    }

    /// Name shown in the game's installation review.
    pub(super) fn display_name(self) -> &'static str {
        self.display_name
    }

    /// Expected version in readiness responses.
    pub(super) fn version(self) -> &'static str {
        self.version
    }

    /// Verifies the bytes of the expected ELF64 executable through the pinned SHA-256.
    fn verify(self, bytes: Vec<u8>) -> Option<VerifiedExecutable> {
        if bytes.len() != self.asset_size || !bytes.starts_with(b"\x7fELF\x02\x01") || bytes.get(18..20) != Some(&[62, 0]) {
            return None;
        }

        let matches = digest(&SHA256, &bytes)
            .as_ref()
            .iter()
            .zip(self.asset_sha256.as_bytes().chunks_exact(2))
            .all(|(byte, pair)| std::str::from_utf8(pair).ok().and_then(|hex| u8::from_str_radix(hex, 16).ok()) == Some(*byte))
            && self.asset_sha256.len() == 64;

        matches.then_some(VerifiedExecutable(bytes))
    }

    /// Downloads one pinned GitHub release asset over bounded direct HTTPS.
    ///
    /// # Errors
    /// Rejects off-origin and downgrade redirects, oversized or invalid data, and canceled downloads.
    fn download(self, context: &Context) -> Result<VerifiedExecutable, String> {
        let agent: ureq::Agent = ureq::Agent::config_builder()
            .proxy(None)
            .max_redirects(0)
            .https_only(true)
            .timeout_global(Some(Duration::from_secs(20)))
            .tls_config(
                ureq::tls::TlsConfig::builder()
                    .root_certs(ureq::tls::RootCerts::PlatformVerifier)
                    .build(),
            )
            .build()
            .into();
        let mut target = Url::parse(self.asset_url).map_err(|_| DOWNLOAD_ERROR)?;

        for _ in 0..3 {

            if context.cancelled() {
                return Err(CANCELLED.into());
            }

            let mut response = agent
                .get(target.as_str())
                .header("Accept", "application/octet-stream")
                .call()
                .map_err(|_| DOWNLOAD_ERROR)?;

            if response.status() == 200 {
                return self.read_download(context, response.body_mut().as_reader());
            }

            if !response.status().is_redirection() {
                break;
            }

            let location = response
                .headers()
                .get("location")
                .and_then(|header| header.to_str().ok())
                .ok_or(DOWNLOAD_ERROR)?;

            target = redirect(&target, location).ok_or(DOWNLOAD_ERROR)?;

        }

        Err(DOWNLOAD_ERROR.into())
    }

    /// Reads at most the pinned size and one extra byte, checking cancellation between reads.
    ///
    /// # Errors
    /// Returns an error if the transfer is canceled, truncated, oversized, or fails verification.
    fn read_download(self, context: &Context, reader: impl Read) -> Result<VerifiedExecutable, String> {
        let mut reader = reader.take(self.asset_size as u64 + 1);
        let mut bytes = Vec::with_capacity(self.asset_size + 1);
        let mut buffer = [0; 32 * 1024];

        while !context.cancelled() {

            let count = reader.read(&mut buffer).map_err(|_| DOWNLOAD_ERROR)?;

            if count == 0 {
                return self.verify(bytes).ok_or_else(|| VERIFY_ERROR.into());
            }

            bytes.extend_from_slice(&buffer[..count]);

        }

        Err(CANCELLED.into())
    }
}

/// Resolves redirects only to GitHub's HTTPS release asset host.
fn redirect(current: &Url, location: &str) -> Option<Url> {
    let next = current.join(location).ok()?;

    (next.scheme() == "https"
        && next.host_str() == Some("release-assets.githubusercontent.com")
        && next.port().is_none()
        && next.username().is_empty()
        && next.password().is_none()
        && next.fragment().is_none())
    .then_some(next)
}

/// Open directories keep filesystem operations anchored inside the configured profile.
pub(super) struct Install {
    companion_dir: OwnedFd,
    companion_path: PathBuf,
    release_dir: OwnedFd,
}

impl Install {
    /// Opens a cache keyed by both the approved plugin ZIP and the curated native binary digest.
    ///
    /// # Errors
    /// Rejects a relative profile, symlinks, and non-private or inaccessible cache directories.
    pub(super) fn open(root: &Path, release: Release, create: bool) -> Result<Option<Self>, String> {
        if !root.is_absolute() {
            return Err(STORAGE_ERROR.into());
        }

        let profile = open(root, DIRECTORY_FLAGS, Mode::empty()).map_err(|_| STORAGE_ERROR)?;

        let Some(store) = directory(&profile, STORE, create)? else {
            return Ok(None);
        };

        let Some(companion_dir) = directory(&store, release.companion_id, create)? else {
            return Ok(None);
        };

        let Some(packages) = directory(&companion_dir, "packages", create)? else {
            return Ok(None);
        };

        let Some(package) = directory(&packages, release.package_sha256, create)? else {
            return Ok(None);
        };

        let Some(release_dir) = directory(&package, release.asset_sha256, create)? else {
            return Ok(None);
        };

        Ok(Some(Self {
            companion_dir,
            companion_path: root.join(STORE).join(release.companion_id),
            release_dir,
        }))
    }

    /// Creates the persistent private data folder alongside the versioned cache.
    ///
    /// # Errors
    /// Rejects unsafe or inaccessible storage.
    pub(super) fn data_dir(&self) -> Result<PathBuf, String> {
        directory(&self.companion_dir, "data", true)?.ok_or(STORAGE_ERROR)?;
        Ok(self.companion_path.join("data"))
    }

    /// Checks whether the cache has a structurally valid file without reading it on the main thread.
    ///
    /// # Errors
    /// Rejects unsafe or inaccessible storage.
    pub(super) fn staged(root: &Path, release: Release) -> Result<bool, String> {
        let Some(install) = Self::open(root, release, false)? else {
            return Ok(false);
        };

        Ok(install.file(release)?.is_some())
    }

    /// Reads and validates the cached executable before every start.
    ///
    /// # Errors
    /// Rejects unreadable or corrupt executables.
    pub(super) fn cached(&self, release: Release) -> Result<Option<VerifiedExecutable>, String> {
        let Some(file) = self.file(release)? else { return Ok(None) };
        let mut bytes = Vec::with_capacity(release.asset_size + 1);

        file.take(release.asset_size as u64 + 1)
            .read_to_end(&mut bytes)
            .map_err(|_| STORAGE_ERROR)?;
        Ok(release.verify(bytes))
    }

    /// Installs a missing or corrupt asset using a private temporary file and atomic replacement.
    ///
    /// # Errors
    /// Returns storage, transfer, verification or cancellation failures.
    pub(super) fn provision(context: &Context, root: &Path, release: Release) -> Result<(), String> {
        if context.cancelled() {
            return Err(CANCELLED.into());
        }

        let install = Self::open(root, release, true)?.ok_or(STORAGE_ERROR)?;

        if install.cached(release)?.is_some() {
            return Ok(());
        }

        context.progress(json!({"status":"downloading"}));

        let bytes = release.download(context)?;

        if context.cancelled() {
            return Err(CANCELLED.into());
        }

        install.store(&bytes)
    }

    /// Opens a private regular file without following links or blocking on a special file.
    ///
    /// # Errors
    /// Rejects inaccessible paths and non-regular or shared files.
    fn file(&self, release: Release) -> Result<Option<File>, String> {
        let flags = OFlags::RDONLY | OFlags::NOFOLLOW | OFlags::NONBLOCK | OFlags::CLOEXEC;

        let file = match openat(&self.release_dir, EXECUTABLE, flags, Mode::empty()) {
            Ok(descriptor) => File::from(descriptor),
            Err(Errno::NOENT) => return Ok(None),
            Err(_) => return Err(STORAGE_ERROR.into()),
        };

        let metadata = file.metadata().map_err(|_| STORAGE_ERROR)?;

        if !metadata.is_file() || metadata.uid() != geteuid().as_raw() || metadata.mode() & 0o7777 != FILE_MODE || metadata.nlink() != 1 {
            return Err(STORAGE_ERROR.into());
        }

        Ok((metadata.len() == release.asset_size as u64).then_some(file))
    }

    /// Publishes verified bytes atomically inside the already-open cache directory.
    ///
    /// # Errors
    /// Returns a storage error if the private file cannot be created, synchronized, or renamed.
    fn store(&self, bytes: &VerifiedExecutable) -> Result<(), String> {
        let directory = PathBuf::from(format!("/proc/self/fd/{}", self.release_dir.as_raw_fd()));
        let mut temporary = tempfile::NamedTempFile::new_in(&directory).map_err(|_| STORAGE_ERROR)?;

        fchmod(temporary.as_file(), Mode::from_bits_truncate(FILE_MODE)).map_err(|_| STORAGE_ERROR)?;
        temporary.write_all(&bytes.0).map_err(|_| STORAGE_ERROR)?;
        temporary.as_file().sync_all().map_err(|_| STORAGE_ERROR)?;
        temporary.persist(directory.join(EXECUTABLE)).map_err(|_| STORAGE_ERROR)?;
        Ok(())
    }
}

/// Opens one owned fixed child directory. Directory creation never follows a symlink.
///
/// # Errors
/// Rejects a directory with unexpected ownership or permissions.
fn directory(parent: impl AsFd, name: &str, create: bool) -> Result<Option<OwnedFd>, String> {
    if create {
        match mkdirat(&parent, name, DIRECTORY_MODE) {
            Ok(()) | Err(Errno::EXIST) => (),
            Err(_) => return Err(STORAGE_ERROR.into()),
        }
    }

    let file = match openat(&parent, name, DIRECTORY_FLAGS, Mode::empty()) {
        Ok(descriptor) => File::from(descriptor),
        Err(Errno::NOENT) if !create => return Ok(None),
        Err(_) => return Err(STORAGE_ERROR.into()),
    };

    let metadata = file.metadata().map_err(|_| STORAGE_ERROR)?;

    if metadata.uid() != geteuid().as_raw() || metadata.mode() & 0o7777 != 0o700 {
        return Err(STORAGE_ERROR.into());
    }

    Ok(Some(file.into()))
}

impl VerifiedExecutable {
    /// Seals an anonymous executable so the cache cannot change between verification and exec.
    ///
    /// # Errors
    /// Returns an error if Linux refuses an executable memory file or sealing.
    pub(super) fn seal(self) -> Result<File, String> {
        let unavailable = "Could not seal the verified Snapmaker U1 executable.";
        let flags = MemfdFlags::CLOEXEC | MemfdFlags::ALLOW_SEALING;

        // Linux before 6.3 uses implicit executable memfds and rejects the explicit flag.
        let descriptor = match memfd_create("nooken-snapmaker-u1", flags | MemfdFlags::EXEC) {
            Ok(descriptor) => descriptor,
            Err(Errno::INVAL) => memfd_create("nooken-snapmaker-u1", flags).map_err(|_| unavailable)?,
            Err(_) => return Err(unavailable.into()),
        };

        let mut file = File::from(descriptor);

        file.write_all(&self.0).map_err(|_| unavailable)?;
        fchmod(&file, Mode::from_bits_truncate(0o500)).map_err(|_| unavailable)?;

        let seals = SealFlags::SEAL | SealFlags::SHRINK | SealFlags::GROW | SealFlags::WRITE;

        fcntl_add_seals(&file, seals).map_err(|_| unavailable)?;
        Ok(file)
    }
}

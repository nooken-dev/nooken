//! Project drawer. Enumeration only returns metadata. A selected file is
//! opened on a worker, checked again, then passed to the same staged binary
//! transfer used by the island vault. No operation executes a source file.
use crate::{files, jobs::Context, save};
use serde_json::{Value, json};
#[cfg(any(windows, test))]
use std::fs;

#[cfg(windows)]
use std::{
    fs::OpenOptions,
    os::windows::{
        fs::{MetadataExt, OpenOptionsExt},
        io::AsRawHandle,
    },
};

use std::{
    fs::{File, Metadata},
    io::{Read, Seek},
    path::{Path, PathBuf},
    sync::OnceLock,
    time::Instant,
};

use uuid::Uuid;

#[cfg(windows)]
use windows::Win32::{
    Foundation::HANDLE,
    Storage::FileSystem::{
        BY_HANDLE_FILE_INFORMATION, FILE_ATTRIBUTE_HIDDEN, FILE_ATTRIBUTE_REPARSE_POINT, FILE_ATTRIBUTE_SYSTEM, FILE_FLAG_BACKUP_SEMANTICS,
        FILE_FLAG_OPEN_REPARSE_POINT, FILE_READ_ATTRIBUTES, FILE_SHARE_READ, FILE_SHARE_WRITE, GetFileInformationByHandle,
    },
};

#[cfg(unix)]
#[path = "../../linux/bridge/src/drawer.rs"]
mod linux;
#[cfg(target_os = "linux")]
pub(crate) use linux::project_text;
#[cfg(unix)]
use linux::{Pins, send};
#[cfg(all(test, target_os = "linux"))]
mod linux_tests;

type Result<T> = std::result::Result<T, String>;
const PROJECT: &str = "Choose a linked project folder at a work desk.";
const TRAVERSAL: &str = "Use a plain relative path inside this project. Links and private folders stay outside the drawer.";
const INVALID: &str = "This file is private, hidden, or unavailable.";
const MODIFIED: &str = "This project file changed. Refresh, then select it again.";
const CANCELLED: &str = "Transfer cancelled.";
const MAX_DEPTH: usize = 32;
const MAX_FILES: usize = 10_000;
const MAX_NAMES: usize = 1_500_000;
const MAX_PATH: usize = 2048;
#[cfg(windows)]
const ATTR_MASK: u32 = FILE_ATTRIBUTE_REPARSE_POINT.0 | FILE_ATTRIBUTE_HIDDEN.0 | FILE_ATTRIBUTE_SYSTEM.0;

fn normal(name: &str) -> bool {
    let base = name.split('.').next().unwrap_or("").trim_end().to_ascii_uppercase();

    !name.is_empty()
        && name.len() <= 236
        && !name.starts_with(['.', '~', '$'])
        && !name.ends_with([' ', '.', '~'])
        && !name.contains(['<', '>', ':', '"', '/', '\\', '|', '?', '*'])
        && !name
            .chars()
            .any(|c| c.is_control() || matches!(c,'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}'))
        && !matches!(base.as_str(), "NUL" | "CON" | "PRN" | "AUX" | "CLOCK$" | "CONIN$" | "CONOUT$")
        && !(base.chars().count() == 4 && (base.starts_with("COM") || base.starts_with("LPT")) && base.ends_with(|c: char| c.is_numeric()))
}

fn private(s: &str) -> bool {
    // Apply the same filename rules to discovery and to every transfer.
    // Never load candidate contents just to show a list of project files.
    let parts = s.split(|c: char| !c.is_ascii_alphanumeric());

    if parts.clone().any(|p| {
        matches!(
            p,
            "env"
                | "dotenv"
                | "secret"
                | "secrets"
                | "secretkey"
                | "secretkeys"
                | "passwd"
                | "password"
                | "passwords"
                | "credential"
                | "credentials"
                | "auth"
                | "oauth"
                | "oauth2"
                | "apikey"
                | "apikeys"
                | "authtoken"
                | "token"
                | "tokens"
                | "accesstoken"
                | "refreshtoken"
                | "accesskey"
                | "privatekey"
                | "keyring"
                | "keychain"
                | "session"
                | "sessions"
                | "cookies"
                | "cookie"
                | "netrc"
                | "ssh"
                | "aws"
                | "gcloud"
                | "kubeconfig"
                | "keystore"
                | "vault"
                | "wallet"
                | "passwordstore"
        )
    }) {
        return true;
    }

    let compact = parts.collect::<String>();

    [
        "apikey",
        "clientsecret",
        "accesstoken",
        "refreshtoken",
        "authtoken",
        "privatekey",
        "serviceaccount",
        "accesskey",
        "idrsa",
        "ided25519",
        "idecdsa",
        "iddsa",
        "authconfig",
        "passwords",
    ]
    .iter()
    .any(|needle| compact.contains(needle))
}

fn allowed(name: &str, dir: bool) -> bool {
    if !normal(name) {
        return false;
    }

    let s = name.to_ascii_lowercase();

    if private(&s) {
        return false;
    }

    if dir {
        !matches!(
            s.as_str(),
            "node_modules"
                | "bower_components"
                | "vendor"
                | "target"
                | "build"
                | "dist"
                | "out"
                | "obj"
                | "bin"
                | "coverage"
                | "__pycache__"
                | "venv"
                | "site-packages"
                | "cache"
                | "caches"
                | "tmp"
                | "temp"
                | "logs"
                | "system volume information"
                | "appdata"
                | "programdata"
                | "windows"
                | "lost+found"
                | "deriveddata"
        )
    } else {

        let ext = s.rsplit('.').next().unwrap_or("");

        !matches!(s.as_str(), "desktop.ini" | "thumbs.db" | "ntuser.dat" | "npm-debug.log")
            && !matches!(
                ext,
                "pem"
                    | "key"
                    | "keys"
                    | "crt"
                    | "cer"
                    | "der"
                    | "csr"
                    | "asc"
                    | "gpg"
                    | "pfx"
                    | "p12"
                    | "jks"
                    | "kdbx"
                    | "kdb"
                    | "ppk"
                    | "keytab"
                    | "ovpn"
                    | "p8"
                    | "pkcs8"
                    | "licx"
                    | "sqlite"
                    | "sqlite3"
                    | "db"
                    | "db3"
                    | "bak"
                    | "swp"
                    | "tmp"
                    | "part"
                    | "temp"
                    | "pdb"
                    | "dll"
                    | "exe"
                    | "msi"
                    | "o"
                    | "pyc"
                    | "class"
                    | "lnk"
                    | "url"
                    | "appref-ms"
            )

    }
}

fn segments(path: &str) -> Result<Vec<&str>> {
    if path.is_empty() || path.len() > MAX_PATH {
        return Err(TRAVERSAL.into());
    }

    let parts = path.split('/').collect::<Vec<_>>();

    if parts.len() > MAX_DEPTH || !parts.iter().all(|p| normal(p)) {
        return Err(TRAVERSAL.into());
    }

    Ok(parts)
}

#[cfg(windows)]
fn visible(meta: &Metadata) -> bool {
    meta.file_attributes() & ATTR_MASK == 0
}

// Keep a handle to each validated directory without FILE_SHARE_DELETE until
// the operation ends. A junction cannot replace an ancestor mid-transfer.
#[cfg(windows)]
#[derive(Default)]
struct Pins(Vec<File>);

#[cfg(windows)]
impl Pins {
    fn directory(&mut self, path: &Path) -> Result<()> {
        let file = OpenOptions::new()
            .access_mode(FILE_READ_ATTRIBUTES.0)
            .share_mode(FILE_SHARE_READ.0 | FILE_SHARE_WRITE.0)
            .custom_flags(FILE_FLAG_BACKUP_SEMANTICS.0 | FILE_FLAG_OPEN_REPARSE_POINT.0)
            .open(path)
            .map_err(|_| TRAVERSAL)?;
        let meta = file.metadata().map_err(|_| TRAVERSAL)?;

        if !meta.is_dir() || !visible(&meta) || path.canonicalize().map_err(|_| TRAVERSAL)? != path {
            return Err(TRAVERSAL.into());
        }

        self.0.push(file);
        Ok(())
    }

    fn walk(&mut self, base: &Path, parts: &[&str], create: bool) -> Result<PathBuf> {
        if !parts.iter().all(|part| allowed(part, true)) {
            return Err(TRAVERSAL.into());
        }

        let mut parent = base.to_owned();

        for part in parts {

            parent.push(part);

            if create && !parent.try_exists().map_err(|_| TRAVERSAL)? {
                fs::create_dir(&parent).map_err(|_| "Could not create this project folder.")?;
            }

            self.directory(&parent)?;

        }

        Ok(parent)
    }
}

#[cfg(windows)]
fn plain_file(path: &Path) -> Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_READ.0)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT.0)
        .open(path)
        .map_err(|_| "This file is unavailable or busy. Refresh and try again.")?;
    let meta = file.metadata().map_err(|_| INVALID)?;

    if !meta.is_file() || !visible(&meta) || path.canonicalize().map_err(|_| INVALID)? != path {
        return Err(INVALID.into());
    }

    let mut info = BY_HANDLE_FILE_INFORMATION::default();

    // SAFETY: File owns the handle for the entire call. info is writable.
    unsafe { GetFileInformationByHandle(HANDLE(file.as_raw_handle()), &mut info) }.map_err(|_| INVALID)?;

    if info.nNumberOfLinks != 1 {
        return Err("Linked files stay outside the drawer.".into());
    }

    Ok(file)
}

fn project(root: &Path, args: &Value) -> Result<(PathBuf, Pins)> {
    let raw = args["project"].as_str().ok_or(PROJECT)?;
    let path = Path::new(raw);

    if !path.is_absolute() {
        return Err(PROJECT.into());
    }

    // Validate the configured spelling before touching a disk location.
    // Only explicit project links and the two built-in corners qualify.
    if path != root.join("Studio") && path != root.join("Field Notes") {

        let registered = save::prefs(root, "projects", "")?;

        let found = registered.as_object().is_some_and(|all| {
            all.values()
                .any(|entry| entry["path"].as_str().is_some_and(|saved| Path::new(saved) == path))
        });

        if !found {
            return Err(PROJECT.into());
        }

    }

    let base = root.canonicalize().map_err(|_| PROJECT)?;
    #[cfg(windows)]
    let raw_meta = path.symlink_metadata().map_err(|_| PROJECT)?;

    #[cfg(windows)]
    if !raw_meta.is_dir() || !visible(&raw_meta) {
        return Err(PROJECT.into());
    }

    let folder = path.canonicalize().map_err(|_| PROJECT)?;

    if base.starts_with(&folder)
        || folder.starts_with(base.join("Objects"))
        || folder.parent().is_none()
        || folder.file_name().and_then(|s| s.to_str()).is_none_or(|name| !allowed(name, true))
    {
        return Err(PROJECT.into());
    }

    #[cfg(windows)]
    let pins = {

        let mut pins = Pins::default();

        pins.directory(&folder)?;
        pins

    };

    #[cfg(unix)]
    let pins = Pins::open(path, &folder)?;

    Ok((folder, pins))
}

// The ticket ties an import to a row the current process actually offered.
// Include metadata so a stale selection cannot silently read a new revision.
fn ticket(base: &Path, relative: &str, meta: &Metadata) -> String {
    static KEY: OnceLock<[u8; 32]> = OnceLock::new();

    let key = KEY.get_or_init(|| {

        let mut out = [0; 32];

        out[..16].copy_from_slice(Uuid::new_v4().as_bytes());
        out[16..].copy_from_slice(Uuid::new_v4().as_bytes());
        out

    });

    let mut hash = blake3::Hasher::new_keyed(key);

    hash.update(base.as_os_str().as_encoded_bytes());
    hash.update(&[0]);
    hash.update(relative.as_bytes());
    hash.update(&meta.len().to_le_bytes());

    #[cfg(windows)]
    {
        hash.update(&meta.last_write_time().to_le_bytes());
        hash.update(&meta.creation_time().to_le_bytes());
    }

    #[cfg(unix)]
    linux::stamp(&mut hash, meta);
    hash.finalize().to_hex()[..32].to_owned()
}

fn scan(ctx: &Context, base: &Path, args: &Value, #[cfg(unix)] pins: &Pins) -> Result<Value> {
    let query = args["search"].as_str().unwrap_or("");

    if query.len() > 1024 {
        return Err("Use a shorter search.".into());
    }

    let lowered = query.to_lowercase();
    let words: Vec<_> = lowered.split_whitespace().collect();

    #[cfg(windows)]
    let walker = ignore::WalkBuilder::new(base)
        .hidden(true)
        .parents(false)
        .git_global(false)
        .git_exclude(false)
        .follow_links(false)
        .require_git(false)
        .max_depth(Some(MAX_DEPTH))
        .sort_by_file_name(|a, b| a.cmp(b))
        .filter_entry(|e| {

            if e.depth() == 0 {
                return true;
            }

            let Some(ft) = e.file_type() else {
                return false;
            };

            let Some(name) = e.file_name().to_str() else {
                return false;
            };

            (ft.is_dir() || ft.is_file()) && allowed(name, ft.is_dir()) && (!ft.is_dir() || e.metadata().is_ok_and(|m| visible(&m)))

        })
        .build();

    let mut entries = Vec::new();
    let mut names = 0usize;
    let mut limited = false;
    let mut skipped = 0usize;
    let mut last = Instant::now();
    let mut overlong = 0usize;

    let mut accept = |relative: &str, meta: &Metadata| {

        if relative.len() > MAX_PATH {

            overlong += 1;
            return true;

        }

        if !words.is_empty() {

            let lower = relative.to_lowercase();

            if words.iter().any(|w| !lower.contains(*w)) {
                return true;
            }

        }

        names += relative.len();

        if entries.len() >= MAX_FILES || names > MAX_NAMES {

            limited = true;
            return false;

        }

        let file = relative.rsplit('/').next().unwrap_or("");

        entries.push(json!({"relative":relative,"bytes":meta.len(),"kind":files::classify(file),
            "pinnable":files::text_file(file) && meta.len() <= 8*1024*1024 && crate::files::relative_path(relative),
            "ticket":ticket(base,relative,meta)}));

        if last.elapsed().as_millis() > 180 {

            ctx.progress(json!({"found":entries.len()}));
            last = Instant::now();

        }

        true

    };

    #[cfg(windows)]
    for candidate in walker {

        if ctx.cancelled() {
            return Err(CANCELLED.into());
        }

        let Ok(entry) = candidate else {

            skipped += 1;
            continue;

        };

        if !entry.file_type().is_some_and(|ft| ft.is_file()) {
            continue;
        }

        let Some(rel) = entry.path().strip_prefix(base).ok().and_then(Path::to_str) else {
            continue;
        };

        let relative = rel.replace('\\', "/");

        let Ok(meta) = entry.metadata() else {

            skipped += 1;
            continue;

        };

        if visible(&meta) && !accept(&relative, &meta) {
            break;
        }

    }

    #[cfg(unix)]
    {
        skipped += pins.scan(ctx, &mut accept)?;
    }

    Ok(json!({"entries":entries,"limited":limited,"skipped":skipped+overlong}))
}

// Applied only to explicitly selected text, never to unselected files.
// This catches common mislabeled key files without storing or logging data.
fn check_contents(file: &mut File, name: &str) -> Result<()> {
    if !files::text_file(name) {
        return Ok(());
    }

    static SIGNATURE: OnceLock<regex::Regex> = OnceLock::new();

    let pattern=SIGNATURE.get_or_init(||regex::Regex::new(
        r#"(?im)^[ \t]*(?:-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----|(?:export[ \t]+)?["']?(?:api[_-]?key|client[_-]?secret|access[_-]?token|refresh[_-]?token|aws_secret_access_key|password|private_key)["']?[ \t]*[:=][ \t]*["']?[a-z0-9_+/.\-=]{8,})"#
    ).expect("valid signature"));
    let mut bytes = Vec::new();

    file.take(64 * 1024).read_to_end(&mut bytes).map_err(|_| INVALID)?;
    file.rewind().map_err(|_| INVALID)?;

    if pattern.is_match(&String::from_utf8_lossy(&bytes)) {
        return Err("This text appears to contain a private key or credential. Choose a different file.".into());
    }

    Ok(())
}

fn selected<'a>(base: &Path, pins: &mut Pins, args: &'a Value) -> Result<(&'a str, File, u64)> {
    let relative = args["relative"].as_str().ok_or(TRAVERSAL)?;
    let parts = segments(relative)?;
    let (name, rest) = parts.split_last().ok_or(TRAVERSAL)?;

    if !allowed(name, false) {
        return Err(INVALID.into());
    }

    #[cfg(windows)]
    let file = plain_file(&pins.walk(base, rest, false)?.join(name))?;
    #[cfg(unix)]
    let file = pins.read(rest, name)?;
    let meta = file.metadata().map_err(|_| INVALID)?;

    if args["ticket"] != ticket(base, relative, &meta) {
        return Err(MODIFIED.into());
    }

    Ok((*name, file, meta.len()))
}

fn bring(ctx: &Context, root: &Path, base: &Path, pins: &mut Pins, args: &Value) -> Result<Value> {
    let (name, mut file, len) = selected(base, pins, args)?;

    check_contents(&mut file, name)?;

    if ctx.cancelled() {
        return Err(CANCELLED.into());
    }

    #[cfg(unix)]
    linux::check_store(root)?;
    files::bring(ctx, root, name, file, len)
}

/// Returns a bounded preview as raw pixels so the rendering thread can display it directly.
///
/// # Errors
/// Rejects unavailable, changed, unsupported, or oversized files and propagates cancellation.
fn thumbnail(context: &Context, base: &Path, pins: &mut Pins, arguments: &Value) -> Result<Value> {
    use base64::{Engine, engine::general_purpose::STANDARD};
    use image::ImageDecoder;
    const SKIP: &str = "A preview is unavailable for this photo.";

    let (name, file, bytes) = selected(base, pins, arguments)?;

    if files::classify(name) != files::FileKind::Photo || bytes > 32 * 1024 * 1024 {
        return Err(SKIP.into());
    }

    let mut reader = image::ImageReader::new(std::io::BufReader::new(file))
        .with_guessed_format()
        .map_err(|_| SKIP)?;
    let mut limits = image::Limits::default();

    limits.max_image_width = Some(12000);
    limits.max_image_height = Some(12000);
    limits.max_alloc = Some(160 * 1024 * 1024);
    reader.limits(limits);

    let mut decoder = reader.into_decoder().map_err(|_| SKIP)?;
    let orientation = decoder.orientation().ok();

    if context.cancelled() {
        return Err(CANCELLED.into());
    }

    let image = image::DynamicImage::from_decoder(decoder).map_err(|_| SKIP)?;

    if context.cancelled() {
        return Err(CANCELLED.into());
    }

    let mut resized = image.thumbnail(224, 224);

    if let Some(orientation) = orientation {
        resized.apply_orientation(orientation);
    }

    let thumbnail = resized.into_rgba8();

    Ok(json!({"width":thumbnail.width(),"height":thumbnail.height(),"rgba":STANDARD.encode(thumbnail.into_raw())}))
}

fn unused_name(name: &str, occupied: impl Fn(&str) -> Result<bool>) -> Result<String> {
    let source = Path::new(name);
    let stem = source.file_stem().and_then(|s| s.to_str()).ok_or(INVALID)?;
    let ext = source
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| format!(".{s}"))
        .unwrap_or_default();

    for i in 1..=10000 {

        let candidate = if i == 1 {
            name.to_string()
        } else {

            let suffix = format!(" ({i}){ext}");
            let left = 236usize.saturating_sub(suffix.len());

            if left == 0 {
                break;
            }

            let prefix = &stem[..stem.floor_char_boundary(left.min(stem.len()))];

            format!("{prefix}{suffix}")

        };

        if !allowed(&candidate, false) {
            break;
        }

        if !occupied(&candidate)? {
            return Ok(candidate);
        }

    }

    Err("There is no available name here. Choose another folder.".into())
}

/// Copies a managed asset into the pinned project without overwriting a destination file.
///
/// # Errors
/// Rejects invalid assets, unavailable paths, and private source contents, and propagates transfer failures.
#[cfg(windows)]
fn send(context: &Context, root: &Path, base: &Path, pins: &mut Pins, arguments: &Value) -> Result<Value> {
    let asset = arguments["asset"].as_str().ok_or(INVALID)?;

    if asset.len() != 32 || !asset.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return Err(INVALID.into());
    }

    let objects = root.canonicalize().map_err(|_| INVALID)?.join("Objects");
    let asset_directory = objects.join(asset);
    let stored_files = asset_directory.join("content");

    for folder in [&objects, &asset_directory, &stored_files] {
        pins.directory(folder)?;
    }

    let _metadata = plain_file(&asset_directory.join("object.json"))?;
    let source = files::file_path(root, asset)?;
    let name = source
        .file_name()
        .and_then(|filename| filename.to_str())
        .filter(|filename| allowed(filename, false))
        .ok_or(INVALID)?;
    let mut file = plain_file(&stored_files.join(name))?;

    check_contents(&mut file, name)?;

    let bytes = file.metadata().map_err(|_| INVALID)?.len();

    if context.cancelled() {
        return Err(CANCELLED.into());
    }

    let folder = arguments["folder"].as_str().unwrap_or("");

    let destination = if folder.is_empty() {
        base.to_owned()
    } else {
        pins.walk(base, &segments(folder)?, true)?
    };

    let candidate = unused_name(name, |candidate| {
        destination.join(candidate).try_exists().map_err(|_| TRAVERSAL.into())
    })?;

    let path = destination.join(&candidate);
    let relative = path
        .strip_prefix(base)
        .ok()
        .and_then(Path::to_str)
        .ok_or(TRAVERSAL)?
        .replace('\\', "/");

    if context.cancelled() {
        return Err(CANCELLED.into());
    }

    // Existing export writes a sibling .part, then uses MoveFileW without
    // replacement. A name taken during the copy always wins over our export.
    files::export_asset(context, root, &path, asset)?;
    Ok(json!({"relative":relative,"bytes":bytes,"renamed":candidate!=name}))
}

/// Jobs supported by the linked project drawer.
enum DrawerAction {
    /// List visible project files and their metadata.
    Scan,
    /// Bring a selected project file onto the island.
    Import,
    /// Read a small image preview from a selected project file.
    Thumbnail,
    /// Send a managed island file to the project folder.
    Export,
    /// Return the eligible indices in a filename selection.
    Filter,
}

impl DrawerAction {
    /// Decodes the drawer operation after the project has been validated.
    ///
    /// # Errors
    /// Returns a wire error for a missing or unsupported action name.
    fn parse(action: Option<&str>) -> std::result::Result<Self, &'static str> {
        match action {
            Some("scan") => Ok(Self::Scan),
            Some("import") => Ok(Self::Import),
            Some("thumbnail") => Ok(Self::Thumbnail),
            Some("export") => Ok(Self::Export),
            Some("filter") => Ok(Self::Filter),
            _ => Err("Unknown drawer action."),
        }
    }
}

/// Validates the linked project and runs the requested drawer operation.
///
/// # Errors
/// Rejects cancelled jobs, invalid projects, missing or unsupported actions, and rejected file operations.
pub fn execute(context: &Context, root: &Path, arguments: &Value) -> Result<Value> {
    if context.cancelled() {
        return Err(CANCELLED.into());
    }

    let (base, mut pins) = project(root, arguments)?;

    match DrawerAction::parse(arguments["action"].as_str())? {
        DrawerAction::Scan => scan(
            context,
            &base,
            arguments,
            #[cfg(unix)]
            &pins,
        ),
        DrawerAction::Import => bring(context, root, &base, &mut pins, arguments),
        DrawerAction::Thumbnail => thumbnail(context, &base, &mut pins, arguments),
        DrawerAction::Export => send(context, root, &base, &mut pins, arguments),

        DrawerAction::Filter => {

            let files = arguments["files"].as_array().ok_or(INVALID)?;
            let eligible = files
                .iter()
                .enumerate()
                .filter_map(|(index, name)| name.as_str().filter(|filename| allowed(filename, false)).map(|_| index))
                .collect::<Vec<_>>();

            Ok(json!({"eligible":eligible}))

        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Fixture {
        temp: tempfile::TempDir,
        root: PathBuf,
        project: PathBuf,
        ctx: Context,
    }

    impl Fixture {
        fn new() -> Self {
            let temp = tempfile::tempdir().unwrap();
            let base = temp.path();
            // macOS may put TMPDIR beneath the /var or /tmp symlink. The
            // project must use the same canonical path as a linked work desk.
            #[cfg(unix)]
            let base = base.canonicalize().unwrap();
            let root = base.join("Island");
            let project = base.join("Desk");

            fs::create_dir_all(&project).unwrap();
            fs::create_dir_all(&root).unwrap();
            save::prefs(&root, "projects", &json!({"studio":{"path":project}}).to_string()).unwrap();

            Self {
                temp,
                root,
                project,
                ctx: Context::isolated(),
            }
        }

        fn add(&self, name: &str, body: impl AsRef<[u8]>) {
            let file = self.project.join(name);

            fs::create_dir_all(file.parent().unwrap()).unwrap();
            fs::write(file, body).unwrap();
        }

        fn call(&self, mut args: Value) -> Result<Value> {
            args["project"] = json!(self.project);
            execute(&self.ctx, &self.root, &args)
        }

        fn scan(&self) -> Vec<Value> {
            self.call(json!({"action":"scan"})).unwrap()["entries"].as_array().unwrap().clone()
        }

        fn transfer(&self, mut entry: Value) -> Result<Value> {
            entry["action"] = json!("import");
            self.call(entry)
        }

        fn asset(&self, name: &str, body: &[u8]) -> Value {
            files::bring(&self.ctx, &self.root, name, body, body.len() as u64).unwrap()
        }
    }

    #[test]
    fn an_unknown_drawer_action_still_requires_a_linked_project() {
        let fixture = Fixture::new();

        assert_eq!(
            execute(&fixture.ctx, &fixture.root, &json!({"action":"invalid"})).unwrap_err(),
            PROJECT
        );
        assert_eq!(fixture.call(json!({"action":"invalid"})).unwrap_err(), "Unknown drawer action.");
    }

    #[test]
    fn flat_metadata_scan_skips_private_files_and_honors_gitignore() {
        let f = Fixture::new();

        for name in [
            ".env.local",
            "user.KEY",
            "Settings/client-secret.json",
            "private_key.asc",
            "Notes/keys.pem",
            ".git/config",
            "node_modules/pkg/lib.ts",
            "build/cache.txt",
            "secrets/desk.txt",
            "AUTH/token.txt",
            "api_token.txt",
            "Passwords.csv",
            "ID_RSA",
            "other.ppk",
            "creDentials.xml",
            "ignored.txt",
            "tool.exe",
            ".hidden/picture.png",
            "private/session.json",
            "shortcut.lnk",
            "cached/__pycache__/test.py",
        ] {
            f.add(name, "hidden");
        }

        f.add(".gitignore", "ignored.txt\n");

        for name in [
            "Photos/Spring sky.JPEG",
            "Footage/Morning.mp4",
            "Desk/notes.pdf",
            "Planner/Seed.csv",
            "src/keyboard.rs",
            "src/main.ts",
            "Letter.txt",
            "模型/船.obj",
            "Kit/patch.stl",
            "Music/Pier.ogg",
        ] {
            f.add(name, "never transmit this content in a listing");
        }

        let rows = f.scan();

        assert_eq!(rows.len(), 10, "{rows:?}");

        assert!(
            rows.iter()
                .all(|m| m["ticket"].is_string() && !m.to_string().contains("never transmit"))
        );

        let matches = f.call(json!({"action":"scan","search":"SPR sky photos/"})).unwrap();

        assert_eq!(matches["entries"][0]["relative"], "Photos/Spring sky.JPEG");
        assert_eq!(matches["entries"].as_array().unwrap().len(), 1);
        assert_eq!(matches["entries"][0]["kind"], "photo");
        assert_eq!(
            f.call(json!({"action":"filter","files":["a.pdf","bad.pem","book.stl"," .env"]}))
                .unwrap()["eligible"],
            json!([0, 2])
        );
    }

    #[test]
    fn real_binary_roundtrip_never_overwrites_any_project_file() {
        let f = Fixture::new();
        let body = (0..1_300_000).map(|i| ((i * 13) % 256) as u8).collect::<Vec<_>>();

        f.add("影片/Footage.mov", &body);

        let selection = f.scan().remove(0);
        let prop = f.transfer(selection).unwrap();

        assert_eq!(prop["kind"], "tape");

        let copy = files::file_path(&f.root, prop["asset"].as_str().unwrap()).unwrap();

        assert_eq!(fs::read(copy).unwrap(), body);

        f.add("影片/Footage.mov", "new project edit");

        let args = json!({"action":"export","asset":prop["asset"],"folder":"影片"});
        let out = f.call(args.clone()).unwrap();

        assert_eq!(out["relative"], "影片/Footage (2).mov");
        assert_eq!(out["renamed"], true);
        assert_eq!(f.call(args).unwrap()["relative"], "影片/Footage (3).mov");
        assert_eq!(fs::read(f.project.join("影片/Footage (2).mov")).unwrap(), body);
        assert_eq!(fs::read_to_string(f.project.join("影片/Footage.mov")).unwrap(), "new project edit");

        let nested = f
            .call(json!({"action":"export","asset":prop["asset"],"folder":"From the game/Clips"}))
            .unwrap();

        assert_eq!(nested["relative"], "From the game/Clips/Footage.mov");
        assert_eq!(fs::read(f.project.join("From the game/Clips/Footage.mov")).unwrap(), body);
    }

    #[test]
    fn project_and_path_boundaries_are_checked_on_each_job() {
        let f = Fixture::new();

        f.add("Safe/sheet.csv", "a,b\n01,02");

        let entry = f.scan().remove(0);
        let managed = f.asset("Garden.csv", b"grape,pear\n");

        for path in [
            "",
            "../escape.csv",
            "/outside",
            "Safe/./sheet.csv",
            "../../etc",
            "../Objects",
            "\\\\device\\x",
            "C:\\Windows\\file",
            "A//B",
            "Safe/.git",
            "Safe/.env",
            "C:/Temp/abc",
            "path:stream",
            "folder./test",
            "Lpt1/file",
            "nul.csv",
            "CON .pdf",
            "Safe/..\\garden.csv",
            "secret",
            "target/bad",
            "foo/drive.lnk",
        ] {

            assert!(
                f.call(json!({"action":"import","relative":path,"ticket":entry["ticket"]})).is_err(),
                "{path}"
            );

            if !path.is_empty() && path != "nul.csv" && path != "foo/drive.lnk" {
                assert!(
                    f.call(json!({"action":"export","asset":managed["asset"],"folder":path})).is_err(),
                    "{path}"
                );
            }

        }

        assert!(f.call(json!({"action":"export","asset":"../settings.json"})).is_err());

        let root = f.temp.path();
        let outside = root.join("Other project");

        fs::create_dir_all(&outside).unwrap();

        assert!(execute(&f.ctx, &f.root, &json!({"project":outside,"action":"scan"})).is_err());
        assert!(!f.project.join("Garden.csv").exists());
        assert!(!f.root.join("escape.csv").exists());
    }

    #[test]
    fn stale_forged_and_private_entries_cannot_be_transferred() {
        let f = Fixture::new();

        f.add("report.txt", "before");

        let original = f.scan().remove(0);
        let mut forged = original.clone();

        forged["ticket"] = json!("not-issued");

        assert_eq!(f.transfer(forged), Err(MODIFIED.into()));

        f.add("report.txt", "newer revision");

        assert_eq!(f.transfer(original), Err(MODIFIED.into()));

        f.add("report.txt", "-----BEGIN PRIVATE KEY-----\nplaceholder");

        assert!(f.transfer(f.scan().remove(0)).is_err());

        f.add("report.txt", "api_key=\"placeholder_only\"");

        assert!(f.transfer(f.scan().remove(0)).is_err());

        let private = f.asset("hidden.pem", b"placeholder");

        assert!(f.call(json!({"action":"export","asset":private["asset"]})).is_err());

        let private = f.asset("notes.txt", b"-----BEGIN PRIVATE KEY-----\nplaceholder");

        assert!(f.call(json!({"action":"export","asset":private["asset"]})).is_err());
        assert!(!f.project.join("notes.txt").exists());
    }

    #[test]
    fn links_cannot_redirect_a_copy() {
        let f = Fixture::new();
        let out = f.temp.path().join("Outside");

        fs::create_dir_all(&out).unwrap();
        fs::write(out.join("unrelated.md"), "outside").unwrap();
        fs::hard_link(out.join("unrelated.md"), f.project.join("linked.md")).unwrap();

        #[cfg(windows)]
        assert!(f.transfer(f.scan().remove(0)).is_err());
        #[cfg(unix)]
        assert!(f.scan().is_empty());

        #[cfg(unix)]
        use std::os::unix::fs::symlink as symlink_dir;
        #[cfg(windows)]
        use std::os::windows::fs::symlink_dir;

        if symlink_dir(&out, f.project.join("jump")).is_ok() {

            assert!(f.scan().iter().all(|m| !m["relative"].as_str().unwrap().starts_with("jump/")));

            let prop = f.asset("letter.txt", b"hello");

            assert!(f.call(json!({"action":"export","asset":prop["asset"],"folder":"jump"})).is_err());
            assert!(!out.join("letter.txt").exists());

        }
    }

    #[cfg(unix)]
    #[test]
    fn export_rejects_a_redirected_asset_directory() {
        let f = Fixture::new();
        let asset = f.asset("letter.txt", b"hello");
        let id = asset["asset"].as_str().unwrap();
        let content = f.root.join("Objects").join(id).join("content");
        let elsewhere = f.root.join("elsewhere");

        fs::rename(&content, &elsewhere).unwrap();
        std::os::unix::fs::symlink(&elsewhere, &content).unwrap();

        assert!(f.call(json!({"action":"export","asset":id})).is_err());
        assert!(!f.project.join("letter.txt").exists());
    }

    #[test]
    fn photo_previews_are_explicit_bounded_and_leave_no_vault_copy() {
        let f = Fixture::new();

        image::RgbImage::from_pixel(500, 250, image::Rgb([94, 175, 82]))
            .save(f.project.join("Garden.png"))
            .unwrap();
        f.add("Readme.txt", "text");
        f.add("Fake.jpg", b"not an image");

        for mut entry in f.scan() {

            entry["action"] = json!("thumbnail");

            let result = f.call(entry.clone());

            if entry["relative"] == "Garden.png" {

                let image = result.unwrap();

                assert_eq!(image["width"], 224);
                assert_eq!(image["height"], 112);

                assert!(image["rgba"].as_str().unwrap().len() <= 224 * 224 * 6);

                f.add("Garden.png", "changed");

                assert_eq!(f.call(entry), Err(MODIFIED.into()));

            } else {
                assert!(result.is_err());
            }

        }

        assert!(!f.root.join("Objects").exists());
    }

    #[test]
    fn cancellation_has_no_partial_copy() {
        let f = Fixture::new();
        let file = File::create(f.project.join("large.bin")).unwrap();

        file.set_len(32 * 1024 * 1024).unwrap();
        drop(file);

        let mut args = f.scan().remove(0);

        args["action"] = json!("import");
        args["project"] = json!(f.project);

        let mut jobs = crate::jobs::Jobs::default();
        let started = jobs.start(&f.root, "drawer".into(), args).unwrap();

        jobs.cancel(started["id"].as_u64().unwrap());
        drop(jobs);

        assert!(fs::read_dir(f.root.join("Objects")).map_or(true, |mut rows| rows.next().is_none()));
    }
}

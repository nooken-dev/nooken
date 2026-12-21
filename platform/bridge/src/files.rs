//! Island imports are private copies. A storage move edits the island index,
//! never the source. Opening a project from a workbench is a separate, explicit
//! way to edit real files in place. File writes check the previous content hash.
mod document;
mod kind;

use crate::{
    jobs::{self, Context},
    save,
};

use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde_json::{Value, json};

use std::{
    collections::HashSet,
    fs::{self, File},
    io::{BufReader, Read, Write},
    path::{Component, Path, PathBuf},
    sync::Mutex,
};

use uuid::Uuid;

pub(crate) use document::{read_managed_document, replace_managed_document};
pub use kind::text_file;
pub(crate) use kind::{FileKind, classify};

/// Converts an I/O or serialization failure to the wire error message.
fn msg(error: impl std::fmt::Display) -> String {
    error.to_string()
}

pub(crate) fn safe_leaf(name: &str) -> bool {
    let base = name.split('.').next().unwrap_or("").trim_end_matches(' ').to_uppercase();

    !name.is_empty()
        && name.len() <= 236
        && !name.ends_with([' ', '.'])
        && !name.contains(['<', '>', ':', '"', '/', '\\', '|', '?', '*'])
        && !name.chars().any(char::is_control)
        && !matches!(base.as_str(), "NUL" | "CON" | "PRN" | "AUX" | "CLOCK$" | "CONIN$" | "CONOUT$")
        && !(base.chars().count() == 4 && (base.starts_with("COM") || base.starts_with("LPT")) && base.ends_with(|c: char| c.is_numeric()))
}

fn open_file(root: &Path, args: &Value) -> Result<Value, String> {
    let asset = args["asset"].as_str().ok_or("Choose a file.")?;
    let path = file_path(root, asset)?;
    let vault = root.join("Objects").canonicalize().map_err(msg)?;
    let expected = vault.join(asset).join("content").join(leaf(&path)?);

    if path.canonicalize().map_err(msg)? != expected || !fs::symlink_metadata(&path).map_err(msg)?.is_file() {
        return Err("The island copy is unavailable.".into());
    }

    // Some desktop associations run the file itself. Launch document handlers
    // only for data files, including when the object was imported before this action existed.
    let extension = path.extension().and_then(|ext| ext.to_str()).unwrap_or("").to_ascii_lowercase();

    if matches!(
        extension.as_str(),
        "appimage"
            | "application"
            | "appref-ms"
            | "com"
            | "command"
            | "cpl"
            | "desktop"
            | "dmg"
            | "exe"
            | "hta"
            | "jar"
            | "jnlp"
            | "lnk"
            | "msc"
            | "msi"
            | "msix"
            | "pif"
            | "pkg"
            | "rdp"
            | "reg"
            | "scf"
            | "scr"
            | "url"
            | "website"
            | "webloc"
            | "workflow"
    ) || (cfg!(windows)
        && matches!(
            extension.as_str(),
            "bat"
                | "cmd"
                | "inf"
                | "ins"
                | "isp"
                | "js"
                | "jse"
                | "pl"
                | "ps1"
                | "psm1"
                | "py"
                | "pyw"
                | "rb"
                | "vb"
                | "vbe"
                | "vbs"
                | "ws"
                | "wsc"
                | "wsf"
                | "wsh"
        ))
    {
        return Err("Use Export a copy to open scripts, installers or shortcuts from your desktop.".into());
    }

    #[cfg(windows)]
    return Ok(json!({"path": path}));

    #[cfg(not(windows))]
    {
        use std::process::{Command, Stdio};

        #[cfg(target_os = "linux")]
        let mut handler = {

            let mut gio = Command::new("/usr/bin/gio");

            gio.arg("open");
            gio

        };

        #[cfg(target_os = "macos")]
        let mut handler = Command::new("/usr/bin/open");
        let opened = handler
            .arg(&path)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|status| status.success());

        if !opened {
            return Err(format!("Couldn’t open {}. Check the default app for this file type.", leaf(&path)?));
        }

        Ok(json!({}))
    }
}

fn leaf(path: &Path) -> Result<&str, String> {
    path.file_name()
        .and_then(|n| n.to_str())
        .filter(|s| safe_leaf(s))
        .ok_or_else(|| "Rename this file before bringing it onto the island.".into())
}

fn store(root: &Path, id: &str) -> Result<PathBuf, String> {
    if id.len() != 32 || Uuid::parse_str(id).is_err() {
        return Err("The item has no valid asset.".into());
    }

    Ok(root.join("Objects").join(id))
}

pub fn info(root: &Path, id: &str) -> Result<Value, String> {
    let dir = store(root, id)?;
    let txt = fs::read(dir.join("object.json")).map_err(|_| "The island copy is missing.")?;
    let mut meta: Value = serde_json::from_slice(&txt).map_err(msg)?;
    let name = meta["filename"].as_str().filter(|s| safe_leaf(s)).ok_or("Invalid file name.")?;
    let path = dir.join("content").join(name);

    if !path.is_file() {
        return Err("The island copy is unavailable.".into());
    }

    meta["bytes"] = json!(fs::metadata(&path).map_err(msg)?.len());
    meta["path"] = json!(path);

    for key in ["thumb", "preview"] {

        let p = dir.join(format!("{key}.png"));

        if p.is_file() {
            meta[key] = json!(p);
        }

    }

    Ok(meta)
}

pub fn file_path(root: &Path, id: &str) -> Result<PathBuf, String> {
    Ok(PathBuf::from(info(root, id)?["path"].as_str().ok_or("Missing file.")?))
}

pub(crate) fn confined_copy(root: &Path, id: &str) -> Result<PathBuf, String> {
    let expected = root.canonicalize().map_err(msg)?.join("Objects").join(id).join("content");
    let path = file_path(root, id)?.canonicalize().map_err(msg)?;

    if path.parent() != Some(expected.as_path()) {
        return Err("Use an imported file from this island.".into());
    }

    Ok(path)
}

pub(crate) fn plugin_preview(root: &Path, args: &Value) -> Result<Value, String> {
    const LIMIT: u64 = 8 * 1024;

    let id = args["asset"].as_str().ok_or("Choose an island file.")?;
    let path = confined_copy(root, id)?;
    let file = File::open(path).map_err(|_| "Couldn’t open this island copy.")?;
    let size = file.metadata().map_err(msg)?.len();
    let mut bytes = Vec::new();

    file.take(LIMIT + 1).read_to_end(&mut bytes).map_err(msg)?;

    let truncated = size > LIMIT || bytes.len() as u64 > LIMIT;

    bytes.truncate(LIMIT as usize);
    Ok(json!({"base64": STANDARD.encode(bytes), "size": size, "truncated": truncated}))
}

pub(crate) fn copy(ctx: &Context, mut input: impl Read, mut out: impl Write, total: u64) -> Result<u64, String> {
    let mut buf = vec![0u8; 512 * 1024];
    let mut n = 0u64;
    let mut last = std::time::Instant::now();

    loop {

        if ctx.cancelled() {
            return Err("Transfer cancelled.".into());
        }

        let read = input.read(&mut buf).map_err(msg)?;

        if read == 0 {
            break;
        }

        out.write_all(&buf[..read]).map_err(msg)?;
        n += read as u64;

        if last.elapsed().as_millis() > 200 {

            ctx.progress(json!({"state":"Copying","bytes":n,"total":total}));
            last = std::time::Instant::now()

        }

    }

    if n != total {
        return Err("The source changed during transfer. Try again.".into());
    }

    Ok(n)
}

fn previews(file: &Path, dir: &Path) -> Result<(), String> {
    use image::{ImageDecoder, ImageFormat};

    let mut reader = image::ImageReader::open(file).map_err(msg)?.with_guessed_format().map_err(msg)?;
    let mut limits = image::Limits::default();

    limits.max_image_width = Some(20000);
    limits.max_image_height = Some(20000);
    limits.max_alloc = Some(512 * 1024 * 1024);
    reader.limits(limits);

    let mut decoder = reader.into_decoder().map_err(msg)?;
    let rotation = decoder.orientation().ok();
    let mut bitmap = image::DynamicImage::from_decoder(decoder).map_err(msg)?;

    if let Some(o) = rotation {
        bitmap.apply_orientation(o)
    }

    if bitmap.width() > 3072 || bitmap.height() > 3072 {
        bitmap = bitmap.thumbnail(3072, 3072)
    }

    bitmap.save_with_format(dir.join("preview.png"), ImageFormat::Png).map_err(msg)?;
    bitmap
        .thumbnail(320, 320)
        .save_with_format(dir.join("thumb.png"), ImageFormat::Png)
        .map_err(msg)?;
    Ok(())
}

/// An unpublished copy lives under a fresh UUID.part. Nothing in recovery
/// or the index can see a ZIP entry until all entries are decoded and checked.
/// Keep rollback ownership through publication, including metadata reads.
struct Incoming {
    /// Identifier reserved for this import.
    id: String,
    /// Staged or tentatively published directory owned by this import until commit.
    pending: Option<PathBuf>,
}

impl Drop for Incoming {
    fn drop(&mut self) {
        if let Some(path) = self.pending.take() {
            // Only ever owned by this transaction, never a source path.
            let _ = fs::remove_dir_all(path);
        }
    }
}

impl Incoming {
    /// Stages one managed file and its metadata, allowing image inputs without valid previews to remain generic files.
    ///
    /// # Errors
    /// Returns an error for an invalid name, cancellation, incomplete input, or storage failure.
    fn prepare(context: &Context, root: &Path, name: &str, source: impl Read, bytes: u64) -> Result<Self, String> {
        if !safe_leaf(name) {
            return Err("Choose a valid file name.".into());
        }

        let id = Uuid::new_v4().simple().to_string();
        let staging = store(root, &id)?.with_extension("part");

        fs::create_dir_all(root.join("Objects")).map_err(msg)?;
        fs::create_dir(&staging).map_err(msg)?;

        let incoming = Self {
            id,
            pending: Some(staging.clone()),
        };

        fs::create_dir(staging.join("content")).map_err(msg)?;

        let destination = staging.join("content").join(name);
        let mut file = File::create_new(&destination).map_err(msg)?;

        copy(context, source, &mut file, bytes)?;
        file.sync_all().map_err(msg)?;
        drop(file);

        let mut kind = classify(name);

        if kind == FileKind::Photo {

            context.progress(json!({"state":"Developing photo"}));

            if previews(&destination, &staging).is_err() {
                kind = FileKind::Archive;
            }

        }

        let metadata = json!({"asset":incoming.id,"kind":kind,"name":name,"filename":name,"bytes":bytes,"text":text_file(name)});

        save::atomic(&staging.join("object.json"), metadata.to_string().as_bytes())?;
        Ok(incoming)
    }
}

static PUBLISH: Mutex<()> = Mutex::new(());

fn publish(ctx: &Context, root: &Path, batch: Vec<Incoming>) -> Result<Vec<Value>, String> {
    let _guard = PUBLISH.lock().map_err(msg)?;
    // Drop the pending entries before releasing the recovery lock on error.
    let mut batch = batch;
    let mut results = Vec::with_capacity(batch.len());

    for item in &mut batch {

        if ctx.cancelled() {
            return Err("Transfer cancelled.".into());
        }

        let dest = store(root, &item.id)?;
        let path = item.pending.as_mut().ok_or("Missing staged file.")?;

        if dest.try_exists().map_err(msg)? {
            return Err("This island identifier is already in use.".into());
        }

        fs::rename(&*path, &dest).map_err(msg)?;
        *path = dest;
        results.push(info(root, &item.id)?);

    }

    for item in &mut batch {
        item.pending = None;
    }

    Ok(results)
}

pub(crate) fn bring(ctx: &Context, root: &Path, name: &str, source: impl Read, len: u64) -> Result<Value, String> {
    let staged = Incoming::prepare(ctx, root, name, source, len)?;

    publish(ctx, root, vec![staged])?
        .pop()
        .ok_or_else(|| "Missing imported file.".into())
}

fn import(ctx: &Context, root: &Path, args: &Value) -> Result<Value, String> {
    if let Some(text) = args["text"].as_str() {

        let name = args["name"].as_str().ok_or("Give the document a name.")?;

        if !text_file(name) {
            return Err("Use a text or source file extension.".into());
        }

        return bring(ctx, root, name, text.as_bytes(), text.len() as u64);

    }

    let selected;

    let path = if args["relative"].is_string() {

        selected = project_path(root, args, false)?;
        selected.as_path()

    } else {
        Path::new(args["path"].as_str().ok_or("Choose a file.")?)
    };

    let staged = prepare_file(ctx, root, path)?;

    publish(ctx, root, vec![staged])?
        .pop()
        .ok_or_else(|| "Missing imported file.".into())
}

fn prepare_file(ctx: &Context, root: &Path, path: &Path) -> Result<Incoming, String> {
    if !path.is_absolute() || !path.is_file() {
        return Err("Choose a readable file.".into());
    }

    let file = File::open(path).map_err(msg)?;
    let len = file.metadata().map_err(msg)?.len();

    Incoming::prepare(ctx, root, leaf(path)?, BufReader::new(file), len)
}

/// Independently selected Windows files can succeed separately. Unlike a
/// single archive they share no integrity requirement. Give the game one
/// receipt in selection order, with an explicit reason for every skipped
/// file, so it only commits and redraws the world once per group.
fn file_set(ctx: &Context, root: &Path, args: &Value) -> Result<Value, String> {
    let paths = args["paths"]
        .as_array()
        .filter(|p| (1..=64).contains(&p.len()))
        .ok_or("Invalid file selection.")?;
    let mut batch = Vec::with_capacity(paths.len());
    let mut skipped = Vec::new();

    for (index, path) in paths.iter().enumerate() {

        if ctx.cancelled() {
            return Err("Transfer cancelled.".into());
        }

        let src = Path::new(path.as_str().ok_or("Invalid file selection.")?);
        let name = src.file_name().and_then(|f| f.to_str()).unwrap_or("Unnamed file");

        ctx.progress(json!({"copy_index":index+1,"count":paths.len(),"name":name}));

        match prepare_file(ctx, root, src) {
            Ok(item) => batch.push(item),
            Err(error) => skipped.push(json!({"name":name,"error":error})),
        }

    }

    let items = publish(ctx, root, batch)?;

    Ok(json!({"items":items,"skipped":skipped}))
}

#[cfg(windows)]
pub(crate) fn relative_path(path: &str) -> bool {
    if path.is_empty()
        || path.len() > 4096
        || path.contains([':', '<', '>', '"', '|', '?', '*'])
        || path.chars().any(char::is_control)
        || !Path::new(path).components().all(|p| matches!(p, Component::Normal(_)))
    {
        return false;
    }

    path.split(['\\', '/']).all(|part| {

        let name = part.split('.').next().unwrap_or("").to_uppercase();

        !part.is_empty()
            && part.len() <= 236
            && !part.ends_with(['.', ' '])
            && !part.eq_ignore_ascii_case(".git")
            && !matches!(name.as_str(), "AUX" | "CON" | "PRN" | "NUL" | "CONIN$" | "CONOUT$" | "CLOCK$")
            && !(name.chars().count() == 4
                && (name.starts_with("COM") || name.starts_with("LPT"))
                && name.ends_with(|c: char| c.is_numeric()))

    })
}

#[cfg(unix)]
pub(crate) fn relative_path(path: &str) -> bool {
    !path.is_empty() && path.len() <= 4096 && path.split('/').all(|name| safe_leaf(name) && !name.eq_ignore_ascii_case(".git"))
}

// Compare canonical paths so junctions and links cannot redirect a document save.
pub(crate) fn project_path(root: &Path, args: &Value, new: bool) -> Result<PathBuf, String> {
    let folder = jobs::folder(root, args)?.canonicalize().map_err(msg)?;
    let rel = Path::new(args["relative"].as_str().ok_or("Choose a file in this project.")?);

    if rel.as_os_str().is_empty()
        || rel
            .components()
            .any(|c| !matches!(c,Component::Normal(v) if v.to_str().is_some_and(safe_leaf)&&!v.eq_ignore_ascii_case(".git")))
    {
        return Err("Use a path inside the project folder.".into());
    }

    let path = folder.join(rel);

    if new {

        let mut next = folder.clone();

        // Walk one parent at a time and validate it before creating a deeper
        // directory. A junction or symlink must not redirect a new project file.
        for part in rel.parent().ok_or("Missing project folder.")?.components() {

            next.push(part);

            if !next.try_exists().map_err(msg)? {
                fs::create_dir(&next).map_err(msg)?;
            }

            if next.is_symlink() || !next.is_dir() || !next.canonicalize().map_err(msg)?.starts_with(&folder) {
                return Err("Choose a folder within the project.".into());
            }

        }

    }

    let parent = path.parent().ok_or("Missing project folder.")?.canonicalize().map_err(msg)?;
    let name = leaf(&path)?;

    if !parent.starts_with(&folder) || path.is_symlink() {
        return Err("Stay inside this project. Shortcuts and links are excluded.".into());
    }

    if !new && (!path.is_file() || !path.canonicalize().map_err(msg)?.starts_with(&folder)) {
        return Err("The project file could not be found.".into());
    }

    Ok(parent.join(name))
}

fn index(ctx: &Context, root: &Path, args: &Value) -> Result<Value, String> {
    let dir = jobs::folder(root, args)?;

    let walker = ignore::WalkBuilder::new(&dir)
        .hidden(false)
        .git_global(false)
        .follow_links(false)
        .require_git(false)
        .max_depth(Some(32))
        .filter_entry(|entry| {
            !matches!(
                entry.file_name().to_str(),
                Some(
                    ".git"
                        | ".svn"
                        | ".hg"
                        | "target"
                        | "node_modules"
                        | ".godot"
                        | ".venv"
                        | "__pycache__"
                        | ".cache"
                        | ".next"
                        | "vendor"
                        | ".idea"
                )
            )
        })
        .build();

    let mut names = vec![];

    for e in walker.flatten() {

        if ctx.cancelled() {
            return Err("Search cancelled.".into());
        }

        if !e.file_type().is_some_and(|t| t.is_file()) {
            continue;
        }

        if let Ok(s) = e.path().strip_prefix(&dir)
            && let Some(n) = s.to_str()
            && let Some(file) = e.file_name().to_str()
            && text_file(file)
        {

            names.push(n.replace('\\', "/"));

            if names.len() >= 30000 {
                break;
            }

        }

    }

    names.sort_unstable();
    Ok(json!({"names":names,"project":dir,"limited":names.len()>=30000}))
}

/// The contents selected for an export.
#[derive(Clone, Copy)]
enum ExportContents<'request> {
    /// One managed island file. The wire request can omit its identifier.
    Asset(Option<&'request str>),
    /// A drive containing managed files or bookmarks.
    Archive(&'request [Value]),
}

/// Exports one managed asset to a filename selected by the Windows project drawer.
///
/// # Errors
/// Returns an error for invalid destinations, cancellation, conflicts, or storage failures.
#[cfg(windows)]
pub(crate) fn export_asset(context: &Context, root: &Path, destination: &Path, asset: &str) -> Result<(), String> {
    export(context, root, destination, ExportContents::Asset(Some(asset)))
}

/// Copies the selected contents and publishes the destination without replacing another file.
///
/// # Errors
/// Returns an error for an invalid destination, invalid contents, cancellation, or storage failure.
fn export(context: &Context, root: &Path, destination: &Path, contents: ExportContents<'_>) -> Result<(), String> {
    if !destination.is_absolute() || destination.is_dir() || destination.starts_with(root.join("Objects")) || !safe_leaf(leaf(destination)?)
    {
        return Err("Choose a location outside the island vault.".into());
    }

    if destination.try_exists().map_err(msg)? {
        return Err("This name is taken. Choose a new file name.".into());
    }

    let staging = destination.with_extension(format!("{}.part", Uuid::new_v4()));
    let mut file = File::create_new(&staging).map_err(msg)?;

    let result = (|| {

        match contents {
            ExportContents::Archive(items) => export_archive(context, root, &mut file, items)?,

            ExportContents::Asset(asset) => {

                let source_path = file_path(root, asset.ok_or("Choose an item to export.")?)?;
                let source = File::open(&source_path).map_err(msg)?;
                let bytes = source.metadata().map_err(msg)?.len();

                copy(context, source, &mut file, bytes)?;

            }
        }

        file.sync_all().map_err(msg)?;
        drop(file);
        // Commit without replacing a destination that appeared during the transfer.
        save::publish_new(&staging, destination)

    })();

    if result.is_err() {
        let _ = fs::remove_file(&staging);
    }

    result
}

/// Writes a ZIP export with unique member names and finishes it before the caller publishes it.
///
/// # Errors
/// Returns an error for empty drives, missing or unreadable assets, cancellation, or ZIP write failures.
fn export_archive(context: &Context, root: &Path, file: &mut File, items: &[Value]) -> Result<(), String> {
    if items.is_empty() {
        return Err("Add some files to the drive first.".into());
    }

    let mut archive = zip::ZipWriter::new(file);
    let options = zip::write::SimpleFileOptions::default()
        .large_file(true)
        .compression_method(zip::CompressionMethod::Stored);
    let mut names = HashSet::new();

    for item in items {
        if let Some(url) = item["url"].as_str().filter(|url| crate::web::is_http(url)) {

            let name = unique_name(&mut names, "Bookmark.txt");

            archive.start_file(name, options).map_err(msg)?;
            archive.write_all(url.as_bytes()).map_err(msg)?;

        } else {

            let asset = item["asset"].as_str().ok_or("An item on this drive is missing.")?;
            let path = file_path(root, asset)?;
            let name = unique_name(&mut names, leaf(&path)?);

            archive.start_file(name, options).map_err(msg)?;

            let source = File::open(&path).map_err(msg)?;
            let bytes = source.metadata().map_err(msg)?.len();

            copy(context, source, &mut archive, bytes)?;

        }
    }

    archive.finish().map_err(msg)?;
    Ok(())
}

/// Reserves a ZIP member name, adding a sequence number for case-insensitive collisions.
fn unique_name(names: &mut HashSet<String>, name: &str) -> String {
    let mut candidate = name.to_owned();
    let mut sequence = 1;

    while !names.insert(candidate.to_lowercase()) {

        sequence += 1;
        candidate = format!("{sequence} - {name}");

    }

    candidate
}

fn unpack(ctx: &Context, root: &Path, args: &Value) -> Result<Value, String> {
    let src = Path::new(args["path"].as_str().ok_or("Choose a ZIP file.")?);

    if !src.is_absolute() || !src.is_file() {
        return Err("Choose a readable ZIP file.".into());
    }

    let mut zip = zip::ZipArchive::new(File::open(src).map_err(msg)?).map_err(msg)?;

    if zip.len() > 256 {
        return Err("A drive can hold up to 256 items.".into());
    }

    let mut total = 0u64;
    let mut entries = vec![];

    for i in 0..zip.len() {

        if ctx.cancelled() {
            return Err("Transfer cancelled.".into());
        }

        let entry = zip.by_index(i).map_err(msg)?;
        let path = entry.enclosed_name().ok_or("This archive contains unsafe paths.")?;

        if entry.is_symlink() {
            return Err("This archive contains unsafe paths.".into());
        }

        if entry.is_dir() {
            continue;
        }

        let name = leaf(&path).map_err(|_| format!("ZIP entry {} needs a valid Windows file name.", i + 1))?;

        total = total.saturating_add(entry.size());

        if total > 16 * 1024 * 1024 * 1024 {
            return Err("Please import files individually for archives over 16 GiB.".into());
        }

        entries.push((i, name.to_owned(), entry.size()));

    }

    if entries.is_empty() {
        return Err("There are no files in this ZIP.".into());
    }

    let mut batch = Vec::with_capacity(entries.len());

    for (i, name, len) in entries {

        let entry = zip.by_index(i).map_err(msg)?;

        batch.push(Incoming::prepare(ctx, root, &name, entry.take(len.saturating_add(1)), len)?);

    }

    let objects = publish(ctx, root, batch)?;

    Ok(json!({"items":objects}))
}

fn recover(root: &Path, args: &Value) -> Result<Value, String> {
    let _guard = PUBLISH.lock().map_err(msg)?;
    let mut objects = vec![];
    let known: HashSet<&str> = args["known"].as_array().into_iter().flatten().filter_map(Value::as_str).collect();

    if let Ok(dir) = fs::read_dir(root.join("Objects")) {
        for item in dir.flatten() {
            if let Some(id) = item.file_name().to_str()
                && !known.contains(id)
                && let Ok(meta) = info(root, id)
            {
                objects.push(meta)
            }
        }
    }

    Ok(json!({"items":objects}))
}

/// File operations accepted at the bridge boundary.
enum FileOperation {
    /// Import one file or text document.
    Import,
    /// Import a selection of independent files.
    ImportSelection,
    /// Bring a printed image onto the island.
    Print,
    /// Export an asset or drive.
    Export,
    /// Import a ZIP atomically.
    Unpack,
    /// Find surviving assets missing from the island index.
    Recover,
    /// List text and source paths within a project.
    Index,
    /// Open a file with the platform's registered application.
    OpenFile,
    /// Read a supported text file.
    Read,
    /// Create or replace a supported text file.
    Write,
    /// Read an island asset's metadata.
    Info,
}

impl FileOperation {
    /// Decodes an existing file operation name at the native job boundary.
    ///
    /// # Errors
    /// Returns the wire error for unsupported operation names.
    fn parse(name: &str) -> Result<Self, &'static str> {
        match name {
            "import" => Ok(Self::Import),
            "file_set" => Ok(Self::ImportSelection),
            "print" => Ok(Self::Print),
            "export" => Ok(Self::Export),
            "unpack" => Ok(Self::Unpack),
            "recover" => Ok(Self::Recover),
            "index" => Ok(Self::Index),
            "open_file" => Ok(Self::OpenFile),
            "read" => Ok(Self::Read),
            "write" => Ok(Self::Write),
            "info" => Ok(Self::Info),
            _ => Err("Unrecognized operation."),
        }
    }
}

/// Decodes and runs one file operation requested by a native job or the Unreal bridge.
///
/// # Errors
/// Rejects unknown names and propagates the selected operation's validation, cancellation, or I/O failure.
pub fn execute(context: &Context, root: &Path, name: &str, arguments: &Value) -> Result<Value, String> {
    match FileOperation::parse(name)? {
        FileOperation::Import => import(context, root, arguments),
        FileOperation::ImportSelection => file_set(context, root, arguments),
        FileOperation::Print => crate::plotter::print(context, root, arguments),

        FileOperation::Export => {

            let destination = Path::new(arguments["path"].as_str().ok_or("Choose an export location.")?);

            let contents = match arguments["items"].as_array() {
                Some(items) => ExportContents::Archive(items),
                None => ExportContents::Asset(arguments["asset"].as_str()),
            };

            export(context, root, destination, contents)?;
            Ok(json!({"path":destination}))

        }

        FileOperation::Unpack => unpack(context, root, arguments),
        FileOperation::Recover => recover(root, arguments),
        FileOperation::Index => index(context, root, arguments),
        FileOperation::OpenFile => open_file(root, arguments),
        FileOperation::Read => document::read_from_wire(root, arguments),
        FileOperation::Write => document::write_from_wire(root, arguments),
        FileOperation::Info => info(root, arguments["asset"].as_str().ok_or("Choose an item.")?),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn viewer_reads_only_a_bounded_managed_file_prefix() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("report.example");
        let contents = vec![b'a'; 9000];

        fs::write(&source, &contents).unwrap();

        let item = import(&Context::isolated(), dir.path(), &json!({"path":source})).unwrap();
        let args = json!({"asset": item["asset"], "path": dir.path().join("unused")});
        let preview = plugin_preview(dir.path(), &args).unwrap();

        assert_eq!(preview["size"], 9000);
        assert_eq!(preview["truncated"], true);
        assert_eq!(STANDARD.decode(preview["base64"].as_str().unwrap()).unwrap(), contents[..8192]);

        assert!(plugin_preview(dir.path(), &json!({"asset": source})).is_err());

        #[cfg(unix)]
        {
            let copy = file_path(dir.path(), item["asset"].as_str().unwrap()).unwrap();

            fs::remove_file(&copy).unwrap();
            std::os::unix::fs::symlink(&source, &copy).unwrap();

            assert!(plugin_preview(dir.path(), &args).is_err());
        }
    }

    #[test]
    fn broken_or_unsupported_zip_never_leaves_lost_items_in_recovery() {
        for (second, corrupt) in [("CON.txt", false), ("folder/NUL .csv", false), ("b.txt", true)] {

            let d = tempfile::tempdir().unwrap();
            let ctx = Context::isolated();
            let mut zip = zip::ZipWriter::new(std::io::Cursor::new(Vec::new()));
            let opt = zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Stored);

            zip.start_file("first.txt", opt).unwrap();
            zip.write_all(b"valid first file").unwrap();
            zip.start_file(second, opt).unwrap();
            zip.write_all(b"trailing-file").unwrap();

            let mut bytes = zip.finish().unwrap().into_inner();

            if corrupt {

                let at = bytes.windows(13).position(|v| v == b"trailing-file").unwrap();

                bytes[at] ^= 1;

            }

            let src = d.path().join("sample.zip");

            fs::write(&src, &bytes).unwrap();

            let error = unpack(&ctx, d.path(), &json!({"path":src})).unwrap_err();

            if !corrupt {
                assert!(error.contains("entry 2"), "{error}");
            }

            assert_eq!(fs::read(&src).unwrap(), bytes);
            assert_eq!(recover(d.path(), &json!({})).unwrap()["items"], json!([]));

            if let Ok(mut dir) = fs::read_dir(d.path().join("Objects")) {
                assert!(dir.next().is_none());
            }

        }
    }

    #[test]
    fn unpublished_invisible_and_failed_final_rename_rolls_back_batch() {
        let d = tempfile::tempdir().unwrap();
        let ctx = Context::isolated();
        let root = d.path();
        let old = bring(&ctx, root, "original.txt", &b"retained"[..], 8).unwrap();
        let first = Incoming::prepare(&ctx, root, "one.txt", &b"a"[..], 1).unwrap();
        let next = Incoming::prepare(&ctx, root, "two.txt", &b"b"[..], 1).unwrap();
        let known = json!({"known":[old["asset"]]});

        assert_eq!(recover(root, &known).unwrap()["items"], json!([]));

        let occupied = store(root, &next.id).unwrap();

        fs::write(&occupied, "do not touch").unwrap();

        assert!(publish(&ctx, root, vec![first, next]).is_err());

        assert_eq!(fs::read_to_string(&occupied).unwrap(), "do not touch");
        assert_eq!(recover(root, &known).unwrap()["items"], json!([]));
        assert_eq!(fs::read_dir(root.join("Objects")).unwrap().count(), 2);
        assert_eq!(fs::read_to_string(old["path"].as_str().unwrap()).unwrap(), "retained");
    }

    #[test]
    fn bulk_copies_keep_original_order_and_isolate_unreadable_files() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let ctx = Context::isolated();
        let a = root.join("morning.txt");
        let b = root.join("other").join("morning.txt");

        fs::create_dir(root.join("other")).unwrap();
        fs::write(&a, "coffee").unwrap();
        fs::write(&b, "water").unwrap();

        let missing = root.join("offline.txt");
        let result = file_set(&ctx, root, &json!({"paths":[b,missing,a]})).unwrap();

        assert_eq!(result["skipped"].as_array().unwrap().len(), 1);
        assert_eq!(result["skipped"][0]["name"], "offline.txt");
        assert_eq!(result["items"].as_array().unwrap().len(), 2);

        for (index, expected) in ["water", "coffee"].into_iter().enumerate() {
            assert_eq!(execute(&ctx, root, "read", &result["items"][index]).unwrap()["text"], expected);
        }

        assert_eq!(fs::read_to_string(a).unwrap(), "coffee");
        assert_eq!(fs::read_to_string(b).unwrap(), "water");

        assert!(file_set(&ctx, root, &json!({"paths":[]})).is_err());
        assert!(file_set(&ctx, root, &json!({"paths":vec!["x";65]})).is_err());
    }

    #[test]
    fn island_copy_and_usb_round_trip() {
        let d = tempfile::tempdir().unwrap();
        let ctx = Context::isolated();
        let source = d.path().join("Seaglass.md");

        fs::write(&source, "my original").unwrap();

        let a = import(&ctx, d.path(), &json!({"path":source})).unwrap();

        assert_eq!(a["kind"], "paper");

        let mut patch = execute(&ctx, d.path(), "read", &a).unwrap();

        patch["asset"] = a["asset"].clone();
        patch["text"] = json!("island edit");
        execute(&ctx, d.path(), "write", &patch).unwrap();

        let b = import(&ctx, d.path(), &json!({"path":source})).unwrap();

        assert_ne!(a["asset"], b["asset"]);

        let archive = d.path().join("USB.zip");
        let export_args = json!({"path":archive,"items":[a,b,{"url":"https://example.org"}]});

        assert_eq!(execute(&ctx, d.path(), "export", &export_args).unwrap()["path"], json!(archive));

        assert!(execute(&ctx, d.path(), "export", &export_args).is_err());

        let unpacked = unpack(&ctx, d.path(), &export_args).unwrap();
        let items = unpacked["items"].as_array().unwrap();

        assert_eq!(items.len(), 3);
        assert_eq!(execute(&ctx, d.path(), "read", &items[0]).unwrap()["text"], "island edit");
        assert_eq!(execute(&ctx, d.path(), "read", &items[1]).unwrap()["text"], "my original");
        assert_eq!(execute(&ctx, d.path(), "read", &items[2]).unwrap()["text"], "https://example.org");
        assert_eq!(fs::read_to_string(source).unwrap(), "my original");
        assert_eq!(
            recover(d.path(), &json!({"known":[a["asset"],b["asset"]]})).unwrap()["items"]
                .as_array()
                .unwrap()
                .len(),
            3
        );
    }

    #[test]
    fn a_valid_photo_gets_a_preview_with_its_metadata() {
        let d = tempfile::tempdir().unwrap();
        let name = d.path().join("yellow.png");

        image::RgbImage::from_pixel(500, 150, image::Rgb([255, 228, 22]))
            .save(&name)
            .unwrap();

        let a = import(&Context::isolated(), d.path(), &json!({"path":name})).unwrap();

        assert_eq!(a["kind"], "photo");

        let img = image::open(a["thumb"].as_str().unwrap()).unwrap().to_rgb8();

        assert_eq!(img.width(), 320);
        assert_eq!(img.get_pixel(100, 50).0, [255, 228, 22]);
    }

    #[test]
    fn file_kinds_keep_their_metadata_spellings() {
        for (name, kind, wire_name) in [
            ("Snapshot.PNG", FileKind::Photo, "photo"),
            ("a.flac", FileKind::Disc, "disc"),
            ("A.MOV", FileKind::Tape, "tape"),
            ("a.zip", FileKind::Archive, "archive"),
            ("b.TSX", FileKind::Code, "code"),
            ("c.pdf", FileKind::Pdf, "pdf"),
            ("d.Csv", FileKind::Sheet, "sheet"),
            ("part.3MF", FileKind::Model, "model"),
            ("mail.eml", FileKind::Mail, "mail"),
            ("readme.md", FileKind::Paper, "paper"),
            ("Dockerfile", FileKind::Code, "code"),
        ] {

            assert_eq!(classify(name), kind);
            assert_eq!(json!(kind), wire_name);

        }
    }

    #[test]
    fn invalid_images_are_imported_as_generic_files() {
        let directory = tempfile::tempdir().unwrap();
        let contents = b"unrecognized picture data";
        let metadata = bring(
            &Context::isolated(),
            directory.path(),
            "Broken.png",
            contents.as_slice(),
            contents.len() as u64,
        )
        .unwrap();

        assert_eq!(metadata["kind"], "archive");

        assert!(metadata.get("preview").is_none());
    }

    #[test]
    fn asset_info_preserves_kind_and_custom_fields_from_saved_metadata() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let context = Context::isolated();
        let asset = bring(&context, root, "Letter.txt", &b"hello"[..], 5).unwrap();
        let metadata_path = store(root, asset["asset"].as_str().unwrap()).unwrap().join("object.json");
        let mut metadata: Value = serde_json::from_slice(&fs::read(&metadata_path).unwrap()).unwrap();

        metadata["kind"] = json!("legacy_letter");
        metadata["custom"] = json!({"pinned":true});
        fs::write(metadata_path, metadata.to_string()).unwrap();

        let reloaded = execute(&context, root, "info", &asset).unwrap();

        assert_eq!(reloaded["kind"], "legacy_letter");
        assert_eq!(reloaded["custom"], json!({"pinned":true}));
    }

    #[test]
    fn unknown_file_operations_keep_the_existing_error() {
        let directory = tempfile::tempdir().unwrap();

        assert_eq!(
            execute(&Context::isolated(), directory.path(), "move", &Value::Null).unwrap_err(),
            "Unrecognized operation."
        );
    }

    #[test]
    fn saved_files_can_return_to_the_island() {
        let d = tempfile::tempdir().unwrap();
        let ctx = Context::isolated();
        let mut args = json!({"project":d.path(),"relative":"src/harbour/index.ts","hash":"","create":true,"text":"const x=2;"});

        execute(&ctx, d.path(), "write", &args).unwrap();

        assert_eq!(
            std::fs::read_to_string(d.path().join("src/harbour/index.ts")).unwrap(),
            "const x=2;"
        );

        let mut collect = json!({"project":d.path(),"relative":"src/harbour/index.ts"});
        let imported = import(&ctx, d.path(), &collect).unwrap();

        assert_eq!(imported["kind"], "code");

        collect["relative"] = json!("../outside.ts");

        assert!(import(&ctx, d.path(), &collect).is_err());

        args["relative"] = json!("src/../escape.ts");

        assert!(execute(&ctx, d.path(), "write", &args).is_err());
    }

    #[test]
    fn save_detects_external_changes_and_rejects_escapes() {
        let d = tempfile::tempdir().unwrap();
        let context = Context::isolated();
        let src = d.path().join("sheet.ts");

        fs::write(&src, b"let v=0;").unwrap();

        let mut req = json!({"project":d.path(),"relative":"sheet.ts"});

        req["hash"] = execute(&context, d.path(), "read", &req).unwrap()["hash"].clone();
        req["text"] = json!("let v=1;");

        assert!(execute(&context, d.path(), "write", &req).is_ok());

        fs::write(&src, b"other edit").unwrap();

        assert!(execute(&context, d.path(), "write", &req).is_err());

        assert_eq!(fs::read_to_string(&src).unwrap(), "other edit");
        assert_eq!(index(&Context::isolated(), d.path(), &req).unwrap()["names"], json!(["sheet.ts"]));

        for bad in ["../bad.md", "C:/bad.md", "foo/nul.rs", "bad.ts:sub.rs", ".git/hooks/hook.js"] {

            req["relative"] = json!(bad);

            assert!(project_path(d.path(), &req, true).is_err(), "{bad}")

        }
    }
}

//! Offline island PDF pages. Only a pinned file descriptor crosses into
//! Poppler. Both document parsing and rasterization run off the frame loop.
use base64::{Engine, engine::general_purpose::STANDARD};
use rustix::fs::{CWD, MemfdFlags, Mode, OFlags, ResolveFlags, memfd_create, openat2};
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{Read, Seek},
    os::unix::fs::{FileExt, MetadataExt},
    path::Path,
    process::{Command, Stdio},
    sync::mpsc::{self, Receiver, TryRecvError},
    thread,
    time::{Duration, Instant},
};

const BAD: &str = "This PDF could not be read. Check whether it is damaged or password protected.";
const MISSING: &str = "This island copy is unavailable.";
const TOOLS: &str = "Install Poppler on this Linux computer to read PDF files.";
const MAX_IMAGE: u64 = 16 << 20;
type Result<T> = std::result::Result<T, &'static str>;

fn document(root: &Path, id: &str) -> Result<File> {
    if id.len() != 32 || !id.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(MISSING);
    }
    let dir = openat2(
        CWD,
        root.join("Objects").join(id),
        OFlags::DIRECTORY | OFlags::RDONLY | OFlags::CLOEXEC,
        Mode::empty(),
        ResolveFlags::NO_SYMLINKS,
    )
    .map_err(|_| MISSING)?;
    let regular = |name: &str| -> Result<File> {
        let f = File::from(
            openat2(
                &dir,
                name,
                OFlags::RDONLY | OFlags::CLOEXEC | OFlags::NONBLOCK | OFlags::NOCTTY,
                Mode::empty(),
                ResolveFlags::BENEATH | ResolveFlags::NO_SYMLINKS | ResolveFlags::NO_XDEV,
            )
            .map_err(|_| MISSING)?,
        );
        let meta = f.metadata().map_err(|_| MISSING)?;
        if !meta.is_file() || meta.nlink() != 1 {
            return Err(MISSING);
        }
        Ok(f)
    };
    let meta: Value =
        serde_json::from_reader(regular("object.json")?.take(65536)).map_err(|_| MISSING)?;
    let name = meta["filename"]
        .as_str()
        .filter(|s| crate::files::safe_leaf(s))
        .ok_or(MISSING)?;
    if !name.to_ascii_lowercase().ends_with(".pdf") {
        return Err("Choose a PDF document.");
    }
    let file = regular(&format!("content/{name}"))?;
    if file.metadata().map_err(|_| MISSING)?.len() > 256 << 20 {
        return Err("Choose a PDF up to 256 MiB.");
    }
    let mut header = [0; 5];
    if file.read_exact_at(&mut header, 0).is_err() || &header != b"%PDF-" {
        return Err("This file does not have a PDF header.");
    }
    Ok(file)
}

fn run(
    file: &File,
    program: &str,
    args: &[&str],
    limit: u64,
    stop: &Receiver<()>,
) -> Result<Vec<u8>> {
    // Use a bounded anonymous output file. Poppler can seek on stdin without
    // seeing a user-provided path, browser cookies or the game's environment.
    let mut output = File::from(memfd_create("puffin-page", MemfdFlags::CLOEXEC).map_err(|_| BAD)?);
    let mut child = Command::new("/usr/bin/prlimit")
        .args([
            "--as=1073741824",
            "--cpu=8",
            &format!("--fsize={limit}"),
            "--",
            program,
        ])
        .args(args)
        .arg("/proc/self/fd/0")
        .env_clear()
        .env("LC_ALL", "C")
        .env("HOME", "/nonexistent")
        .current_dir("/")
        .stdin(file.try_clone().map_err(|_| BAD)?)
        .stdout(output.try_clone().map_err(|_| BAD)?)
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| TOOLS)?;
    let start = Instant::now();
    let status = loop {
        match child.try_wait() {
            Ok(Some(exit)) => break exit,
            Ok(None)
                if start.elapsed() < Duration::from_secs(10)
                    && matches!(
                        stop.recv_timeout(Duration::from_millis(12)),
                        Err(mpsc::RecvTimeoutError::Timeout)
                    ) => {}
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                return Err("Opening this PDF took too long.");
            }
        }
    };
    if matches!(status.code(), Some(126 | 127)) {
        return Err(TOOLS);
    }
    if !status.success() || output.metadata().map_err(|_| BAD)?.len() >= limit {
        return Err(BAD);
    }
    output.rewind().map_err(|_| BAD)?;
    let mut bytes = Vec::new();
    output.read_to_end(&mut bytes).map_err(|_| BAD)?;
    Ok(bytes)
}

fn render(file: &File, page: u32, pages: u32, stop: &Receiver<()>) -> Result<(u32, String)> {
    let count = if pages == 0 {
        let info = run(file, "/usr/bin/pdfinfo", &[], 256 << 10, stop)?;
        String::from_utf8_lossy(&info)
            .lines()
            .find_map(|s| s.strip_prefix("Pages:")?.trim().parse::<u32>().ok())
            .filter(|n| (1..=i32::MAX as u32).contains(n))
            .ok_or(BAD)?
    } else {
        pages
    };
    if !(1..=count).contains(&page) {
        return Err("Choose a page in this PDF.");
    }
    let number = page.to_string();
    let bytes = run(
        file,
        "/usr/bin/pdftoppm",
        &[
            "-png",
            "-singlefile",
            "-cropbox",
            "-f",
            &number,
            "-l",
            &number,
            "-scale-to",
            "2048",
        ],
        MAX_IMAGE,
        stop,
    )?;
    if !bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        return Err(BAD);
    }
    Ok((count, STANDARD.encode(bytes)))
}

struct Pending {
    // Dropping this sender cancels the decoder on hide, replacement or shutdown.
    _stop: mpsc::Sender<()>,
    result: Receiver<Result<(u32, String)>>,
}

#[derive(Default)]
pub struct Reader {
    id: String,
    file: Option<File>,
    page: u32,
    pages: u32,
    pending: Option<Pending>,
}

impl Reader {
    fn request(&mut self, page: u32) -> Result<()> {
        let file = self
            .file
            .as_ref()
            .ok_or(MISSING)?
            .try_clone()
            .map_err(|_| BAD)?;
        let pages = self.pages;
        let (cancel, stop) = mpsc::channel();
        let (tx, result) = mpsc::channel();
        thread::Builder::new()
            .name("pdf-page".into())
            .spawn(move || {
                let _ = tx.send(render(&file, page, pages, &stop));
            })
            .map_err(|_| BAD)?;
        self.pending = Some(Pending {
            _stop: cancel,
            result,
        });
        self.page = page;
        Ok(())
    }

    pub fn command(
        &mut self,
        root: &Path,
        _: i64,
        action: &str,
        value: &str,
        _: [i32; 4],
    ) -> std::result::Result<Value, String> {
        match action {
            "open" => {
                self.pending = None;
                self.file = None;
                let page = if value == self.id && self.pages > 0 {
                    self.page
                } else {
                    1
                };
                self.file = Some(document(root, value)?);
                self.id = value.into();
                self.pages = 0;
                self.request(page)?;
            }
            "page" => {
                let page = value.parse::<u32>().map_err(|_| "Invalid page.")?;
                if !(1..=self.pages).contains(&page) || self.pending.is_some() {
                    return Err("Choose a page in this PDF.".into());
                }
                self.request(page)?;
            }
            "hide" => {
                self.pending = None;
                self.file = None;
            }
            "shutdown" => *self = Self::default(),
            "status" | "resize" => {}
            _ => return Err("Invalid reader request.".into()),
        }
        let mut state = json!({"available":true, "visible":self.file.is_some(), "events":[],
            "ready":false, "id":self.id, "page":self.page, "pages":self.pages});
        if let Some(pending) = &self.pending {
            let result = match pending.result.try_recv() {
                Ok(result) => result,
                Err(TryRecvError::Empty) => return Ok(state),
                Err(TryRecvError::Disconnected) => Err(BAD),
            };
            self.pending = None;
            let (pages, image) = result?;
            self.pages = pages;
            state["pages"] = json!(pages);
            state["png"] = Value::String(image);
        }
        state["ready"] = json!(self.file.is_some() && self.pages > 0);
        Ok(state)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, os::unix::fs::symlink};
    const ID: &str = "abcdef1234567890abcdef1234567890";

    #[test]
    fn opens_only_a_regular_island_copy_and_pins_it() {
        let root = tempfile::tempdir().unwrap();
        let dir = root.path().join("Objects").join(ID);
        let file = dir.join("content/Field report #1.PDF");
        let meta = dir.join("object.json");
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(&meta, br#"{"filename":"Field report #1.PDF"}"#).unwrap();
        fs::write(&file, "%PDF-1.7").unwrap();
        let mut pinned = document(root.path(), ID).unwrap();
        let outside = root.path().join("outside.pdf");
        fs::rename(&file, &outside).unwrap();
        symlink(&outside, &file).unwrap();
        assert_eq!(document(root.path(), ID).unwrap_err(), MISSING);
        fs::remove_file(&file).unwrap();
        fs::hard_link(&outside, &file).unwrap();
        assert_eq!(document(root.path(), ID).unwrap_err(), MISSING);
        fs::remove_file(&file).unwrap();
        fs::write(&file, "wrong type").unwrap();
        assert!(document(root.path(), ID).is_err());
        let mut body = String::new();
        pinned.read_to_string(&mut body).unwrap();
        assert_eq!(body, "%PDF-1.7");
        assert!(document(root.path(), "..").is_err());
        fs::write(&meta, br#"{"filename":"../../../outside.pdf"}"#).unwrap();
        assert_eq!(document(root.path(), ID).unwrap_err(), MISSING);
    }

    #[test]
    fn hide_drops_pending_render_and_rejects_stale_navigation() {
        let root = tempfile::tempdir().unwrap();
        let (cancel, stop) = mpsc::channel();
        let (tx, result) = mpsc::channel();
        let mut r = Reader {
            id: ID.into(),
            file: Some(tempfile::tempfile().unwrap()),
            page: 2,
            pages: 3,
            pending: Some(Pending {
                _stop: cancel,
                result,
            }),
        };
        assert!(r.command(root.path(), 0, "page", "4", [0; 4]).is_err());
        let hidden = r.command(root.path(), 0, "hide", "", [0; 4]).unwrap();
        assert_eq!(hidden["visible"], false);
        assert_eq!(hidden["ready"], false);
        assert!(
            stop.try_recv()
                .is_err_and(|e| e == TryRecvError::Disconnected)
        );
        assert!(tx.send(Ok((3, "obsolete".into()))).is_err());
        assert!(r.command(root.path(), 0, "page", "1", [0; 4]).is_err());
    }
}

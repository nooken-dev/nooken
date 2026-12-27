//! Capture offers on the Wayland thread. Only explicit pastes can import files.
use super::{Desktop, file_drop};
use crate::{files, jobs::Context};
use serde_json::{Value, json};

use std::{
    ffi::CStr,
    io::{ErrorKind, Read},
    os::{fd::AsFd, unix::net::UnixStream},
    path::Path,
    time::{Duration, Instant},
};

#[derive(Clone, Copy)]
enum Kind {
    Files,
    Text,
    PluginCommand,
    Data(&'static str),
}

use Kind::*;
const FORMATS: &[(&CStr, Kind)] = &[
    (c"x-special/gnome-copied-files", Files),
    (c"image/png", Data("png")),
    (c"image/jpeg", Data("jpg")),
    (c"image/webp", Data("webp")),
    (c"image/gif", Data("gif")),
    (c"image/bmp", Data("bmp")),
    (c"image/tiff", Data("tiff")),
    (c"image/svg+xml", Data("svg")),
    (c"video/mp4", Data("mp4")),
    (c"video/webm", Data("webm")),
    (c"video/quicktime", Data("mov")),
    (c"audio/mpeg", Data("mp3")),
    (c"audio/wav", Data("wav")),
    (c"audio/ogg", Data("ogg")),
    (c"application/pdf", Data("pdf")),
    (c"application/zip", Data("zip")),
    (c"text/uri-list", Files),
    (c"text/plain;charset=utf-8", Text),
    (c"text/markdown", Data("md")),
    (c"text/html", Data("html")),
    (c"application/octet-stream", Data("bin")),
];

pub(crate) struct Paste {
    reader: UnixStream,
    kind: Kind,
}

impl Desktop {
    pub(crate) fn clipboard_generation(&self) -> u64 {
        self.api
            .as_ref()
            .and_then(|api| api.clipboard.as_ref())
            .map_or(0, |c| c.generation())
    }

    pub(crate) fn request_paste(&self) -> Result<Paste, String> {
        self.request_formats(FORMATS)
    }

    pub(crate) fn request_plugin_copy(&self) -> Result<Paste, String> {
        self.request_formats(&[(c"text/plain;charset=utf-8", PluginCommand), (c"text/plain", PluginCommand)])
    }

    fn request_formats(&self, formats: &[(&CStr, Kind)]) -> Result<Paste, String> {
        let clipboard = self
            .api
            .as_ref()
            .and_then(|api| api.clipboard.as_ref())
            .ok_or("No application clipboard is available.")?;
        let (reader, writer) = UnixStream::pair().map_err(|e| e.to_string())?;
        let names: Vec<_> = formats.iter().map(|(name, _)| *name).collect();
        let kind = clipboard
            .request(&names, writer.as_fd())
            .and_then(|index| formats.get(index))
            .ok_or("This selection cannot be pasted onto the island.")?
            .1;

        Ok(Paste { reader, kind })
    }
}

impl Paste {
    pub(crate) fn receive(self, ctx: &Context, root: &Path) -> Result<Value, String> {
        let limit = match self.kind {
            PluginCommand => 256,
            Files => 64 * 1024,
            Text => 1024 * 1024,
            Data(_) => 64 * 1024 * 1024,
        };

        let bytes = read_offer(self.reader, limit, || ctx.cancelled())?;

        match self.kind {
            PluginCommand => {

                let text = std::str::from_utf8(&bytes).unwrap_or_default().trim();

                if text.starts_with("nooken plugin install ")
                    || text.starts_with("nooken://install/")
                    || text.starts_with("https://plugins.nooken.dev/")
                {
                    Ok(json!({"clipboard_text":text}))
                } else {
                    Ok(json!({}))
                }

            }

            Data(ext) => files::bring(ctx, root, &format!("Clipboard.{ext}"), bytes.as_slice(), bytes.len() as u64),
            Files => selection(&bytes),
            Text => Ok(json!({"clipboard_text": std::str::from_utf8(&bytes).map_err(|_| "Invalid clipboard text.")?})),
        }
    }
}

pub(super) fn read_offer(mut reader: UnixStream, limit: usize, cancelled: impl Fn() -> bool) -> Result<Vec<u8>, &'static str> {
    reader
        .set_read_timeout(Some(Duration::from_millis(150)))
        .map_err(|_| "Couldn't read the clipboard.")?;

    let mut bytes = Vec::new();
    let mut block = [0; 65536];
    let deadline = Instant::now() + Duration::from_secs(10);

    loop {

        if cancelled() || Instant::now() >= deadline {
            return Err("Clipboard transfer interrupted. Copy the item again.");
        }

        match reader.read(&mut block) {
            Ok(0) if bytes.is_empty() => return Err("The clipboard is empty."),
            Ok(0) => return Ok(bytes),
            Ok(n) if bytes.len() + n <= limit => bytes.extend_from_slice(&block[..n]),
            Ok(_) => return Err("Clipboard data is too large. Copy the file itself instead."),

            Err(e) if matches!(e.kind(), ErrorKind::TimedOut | ErrorKind::WouldBlock | ErrorKind::Interrupted) => {
                continue;
            }

            Err(_) => return Err("Couldn't read the clipboard."),
        }

    }
}

pub(crate) fn selection(bytes: &[u8]) -> Result<Value, String> {
    let paths = file_drop::paths(bytes);

    if !paths.is_empty() {
        return Ok(json!({"paths":paths}));
    }

    // Some browsers offer just a URI list for a copied hyperlink.
    if let Ok(text) = std::str::from_utf8(bytes) {

        let links: Vec<_> = text.lines().filter(|s| !s.starts_with('#') && !s.is_empty()).collect();

        if let [link] = links.as_slice()
            && (link.starts_with("https://") || link.starts_with("http://"))
        {
            return Ok(json!({"clipboard_text":link}));
        }

    }

    Err("Copy up to 64 local files or one web link.".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn file_lists_only_import_explicit_local_uris() {
        assert_eq!(
            selection(b"cut\nfile:///tmp/One%20two.dat\r\n").unwrap()["paths"][0],
            "/tmp/One two.dat"
        );

        assert!(selection(b"file://nas/mount/private").is_err());
        assert!(selection(b"/tmp/not-an-offer").is_err());

        assert_eq!(
            selection(b"# link\r\nhttps://example.org/video\r\n").unwrap()["clipboard_text"],
            "https://example.org/video"
        );
    }

    #[test]
    fn receive_is_lossless_and_never_imports_an_oversize_prefix() {
        let temp = tempfile::tempdir().unwrap();

        let read = |kind, bytes: &[u8]| {

            let (reader, mut writer) = UnixStream::pair().unwrap();

            writer.write_all(bytes).unwrap();
            drop(writer);
            Paste { reader, kind }.receive(&Context::isolated(), temp.path())

        };

        assert!(read(Files, &vec![b'x'; 65537]).unwrap_err().contains("too large"));
        assert!(read(Text, &[0xfe]).is_err());

        assert_eq!(read(PluginCommand, b"ordinary clipboard text").unwrap(), json!({}));

        assert!(read(PluginCommand, &[b'x'; 257]).is_err());

        assert_eq!(
            read(PluginCommand, b"nooken plugin install office").unwrap(),
            json!({"clipboard_text": "nooken plugin install office"})
        );

        assert_eq!(read(Text, "a\n海\n".as_bytes()).unwrap()["clipboard_text"], "a\n海\n");

        let item = read(Data("bin"), b"\0\xff\x01").unwrap();
        let file = temp
            .path()
            .join("Objects")
            .join(item["asset"].as_str().unwrap())
            .join("content/Clipboard.bin");

        assert_eq!(std::fs::read(file).unwrap(), [0, 255, 1]);
    }
}

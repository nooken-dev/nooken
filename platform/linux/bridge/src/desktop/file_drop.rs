//! Copy a supported offer from a private Wayland seat on explicit release.
use super::{Action, Client, Desktop, Server, paste};
use crate::{files, jobs::Context};
use libloading::Library;
use serde_json::{Value, json};
use url::Url;

use std::{
    ffi::{CStr, c_char},
    os::{fd::AsRawFd, unix::net::UnixStream},
    path::Path,
    rc::Rc,
};

const LIMIT: usize = 64 * 1024;
const MAX_FILES: usize = 64;
const LEFT: i32 = 0x110;

#[derive(Clone, Copy)]
pub(super) struct Api {
    types: unsafe extern "C" fn(Server, *mut usize) -> *const *const c_char,
    copy: unsafe extern "C" fn(Server, *const c_char, i32) -> i32,
    finish: Action,
}

impl Api {
    pub(super) fn load(lib: &Library) -> Option<Self> {
        // SAFETY: signatures and lifetimes match nooken_wayland.h.
        unsafe {
            Some(Self {
                types: *lib.get(b"pb_drag_types\0").ok()?,
                copy: *lib.get(b"pb_drag_copy\0").ok()?,
                finish: *lib.get(b"pb_drag_copy_finish\0").ok()?,
            })
        }
    }
}

#[derive(Debug, PartialEq, Eq)]
enum Kind {
    Uris,
    Link,
    Text,
    File(Option<String>),
}

fn format(mime: &str) -> Option<(u8, Kind)> {
    let (media, parameters) = mime.split_once(';').unwrap_or((mime, ""));
    let media = media.trim().to_ascii_lowercase();

    // Chromium offers the original bytes with a filename parameter and can
    // also advertise the image or enclosing link as a URL.
    if media == "application/octet-stream"
        && let Some(name) = parameters.trim().strip_prefix("name=")
    {

        let name = name.trim().trim_matches('"');

        return Some((0, Kind::File(files::safe_leaf(name).then(|| name.to_owned()))));

    }

    let image_ext = match media.as_str() {
        "image/png" => "png",
        "image/jpeg" => "jpg",
        "image/webp" => "webp",
        "image/gif" => "gif",
        "image/bmp" => "bmp",
        "image/tiff" => "tiff",
        "image/svg+xml" => "svg",
        _ => "",
    };

    if !image_ext.is_empty() {
        return Some((1, Kind::File(Some(format!("Dropped image.{image_ext}")))));
    }

    match media.as_str() {
        "text/uri-list" => Some((2, Kind::Uris)),
        "x-special/gnome-copied-files" => Some((3, Kind::Uris)),
        "text/x-moz-url" | "text/x-moz-url-data" => Some((4, Kind::Link)),
        "text/plain" if parameters.trim().eq_ignore_ascii_case("charset=utf-8") => Some((5, Kind::Text)),
        "text/plain" | "utf8_string" if parameters.is_empty() => Some((6, Kind::Text)),
        "text/html" => Some((7, Kind::File(Some("Dropped page.html".into())))),
        _ => None,
    }
}

pub(crate) struct Transfer {
    reader: UnixStream,
    kind: Kind,
}

impl Transfer {
    pub(crate) fn receive(self, ctx: &Context, root: &Path) -> Result<Value, String> {
        let limit = match self.kind {
            Kind::Uris | Kind::Link => LIMIT,
            Kind::Text => 1024 * 1024,
            Kind::File(_) => 64 * 1024 * 1024,
        };

        let bytes = paste::read_offer(self.reader, limit, || ctx.cancelled())
            .map_err(|_| "Couldn’t read the dropped item. Try again or drag the file itself.")?;

        match self.kind {
            Kind::Uris => paste::selection(&bytes),
            Kind::Link => browser_link(&bytes),
            Kind::Text => Ok(json!({"clipboard_text": std::str::from_utf8(&bytes).map_err(|_| "Invalid dropped text.")?})),

            Kind::File(name) => {

                let name = name.unwrap_or_else(|| {

                    let ext = image::guess_format(&bytes)
                        .ok()
                        .and_then(|format| format.extensions_str().first().copied())
                        .unwrap_or("bin");

                    format!("Dropped file.{ext}")

                });

                files::bring(ctx, root, &name, bytes.as_slice(), bytes.len() as u64)

            }
        }
    }
}

fn browser_link(bytes: &[u8]) -> Result<Value, String> {
    // Chromium sends UTF-8. Mozilla-style offers can also be UTF-16 with
    // or without a byte order mark. Take the URL line before the title.
    let utf16 = match bytes {
        [0xff, 0xfe, rest @ ..] => Some((rest, true)),
        [0xfe, 0xff, rest @ ..] => Some((rest, false)),
        [0, _, ..] => Some((bytes, false)),
        [_, 0, ..] => Some((bytes, true)),
        _ => None,
    };

    let invalid = "Couldn’t read the dropped link.";
    let decoded;

    let text = if let Some((bytes, little_endian)) = utf16 {

        let (words, trailing) = bytes.as_chunks::<2>();

        if !trailing.is_empty() {
            return Err(invalid.into());
        }

        let decode: fn([u8; 2]) -> u16 = if little_endian { u16::from_le_bytes } else { u16::from_be_bytes };
        let units: Vec<_> = words.iter().copied().map(decode).collect();

        decoded = String::from_utf16(&units).map_err(|_| invalid)?;
        &decoded

    } else {
        std::str::from_utf8(bytes).map_err(|_| invalid)?
    };

    let url = text.trim_start_matches('\u{feff}').lines().next().ok_or(invalid)?;

    paste::selection(url.trim_end_matches('\0').as_bytes())
}

pub(super) fn paths(bytes: &[u8]) -> Vec<String> {
    let Ok(text) = std::str::from_utf8(bytes) else {
        return vec![];
    };

    let mut files = vec![];

    for line in text.lines() {

        // URI lists may contain comments. GNOME also prefixes "copy" or
        // "cut". Never execute the source's requested filesystem operation.
        if line.is_empty() || line.starts_with('#') || matches!(line, "copy" | "cut") {
            continue;
        }

        if line.chars().any(char::is_control) || !line.get(..6).is_some_and(|s| s.eq_ignore_ascii_case("file:/")) {
            continue;
        }

        let Ok(url) = Url::parse(line) else { continue };

        if url.host_str().is_some() || url.query().is_some() || url.fragment().is_some() {
            continue;
        }

        let Ok(path) = url.to_file_path() else {
            continue;
        };

        let Some(name) = path.to_str() else { continue };

        if !path.is_absolute() || name.chars().any(char::is_control) || name.len() > 4096 {
            continue;
        }

        if !files.iter().any(|f| f == name) {

            if files.len() == MAX_FILES {
                return vec![];
            }

            files.push(name.to_owned());

        }

    }

    files
}

impl Desktop {
    fn drop_source(&mut self, slot: i64) -> Option<(&mut Client, Api, *const c_char, Kind)> {
        if self.picker.is_some() || self.incoming_drop.is_some() {
            return None;
        }

        let c = self.input(slot)?;
        let api = c.api.cursor.as_ref()?.island_drop?;

        if !c.buttons.contains(&LEFT) {
            return None;
        }

        // SAFETY: the active view and the source's MIME strings are alive
        // on this dispatch thread until the next Wayland dispatch.
        let (mime, _, kind) = unsafe {

            let mut count = 0;
            let offered = (api.types)(c.server, &raw mut count);

            if offered.is_null() || count == 0 {
                return None;
            }

            std::slice::from_raw_parts(offered, count)
                .iter()
                .copied()
                .filter_map(|mime| {

                    let (rank, kind) = format(CStr::from_ptr(mime).to_str().ok()?)?;

                    Some((mime, rank, kind))

                })
                .min_by_key(|(_, rank, _)| *rank)?

        };

        Some((c, api, mime, kind))
    }

    pub(crate) fn drag_over_island(&mut self, slot: i64) -> bool {
        let Some((c, api, mime, _)) = self.drop_source(slot) else {
            return false;
        };

        // SAFETY: nothing dispatched between reading and choosing the offer.
        unsafe { (api.copy)(c.server, mime, -1) != 0 }
    }

    pub(crate) fn drop_on_island(&mut self, slot: i64) -> Option<Transfer> {
        let (c, api, mime, kind) = self.drop_source(slot)?;
        let app = Rc::downgrade(c.application.as_ref()?);
        let (reader, writer) = UnixStream::pair().ok()?;

        // SAFETY: the library duplicates the fd before returning. Match the
        // original press exactly once, including for iconless drags.
        unsafe {

            if (api.copy)(c.server, mime, writer.as_raw_fd()) == 0 {
                return None;
            }

            c.buttons.remove(&LEFT);
            (c.api.button)(c.server, LEFT, 0);

        }

        self.incoming_drop = Some(app);
        Some(Transfer { reader, kind })
    }

    pub(crate) fn finish_island_drop(&mut self) {
        if let Some(app) = self.incoming_drop.take().and_then(|app| app.upgrade())
            && let Some(api) = app.api.cursor.as_ref().and_then(|cursor| cursor.island_drop)
        {
            // SAFETY: use the original seat, even if the source window closed
            // and its slot now belongs to another application.
            unsafe { (api.finish)(app.display) }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn copy_local_uris_only() {
        assert_eq!(
            paths(b"# hello\r\nfile:///tmp/a%20b%23%2B.mp4\r\nfile://localhost/tmp/%E2%9B%B5.svg\nfile:///tmp/a%20b%23%2B.mp4\n"),
            ["/tmp/a b#+.mp4", "/tmp/⛵.svg"]
        );
        assert_eq!(paths(b"copy\nfile:///home/me/proposal.md\n"), ["/home/me/proposal.md"]);

        assert!(
            paths(b"https://site\nfile://other/tmp/remote\n/tmp/plain\nfile:relative\nfile:///tmp/file%00.mp4\nfile:///tmp/a?b\n")
                .is_empty()
        );
        assert!(paths((0..65).map(|i| format!("file:///tmp/{i}\n")).collect::<String>().as_bytes()).is_empty());
    }

    #[test]
    fn browser_formats_prefer_the_actual_image_and_selected_text() {
        assert_eq!(
            ["text/x-moz-url", "text/html", r#"application/octet-stream;name="Wind ång.png""#]
                .into_iter()
                .filter_map(format)
                .min_by_key(|(rank, _)| *rank),
            Some((0, Kind::File(Some("Wind ång.png".into()))))
        );
        assert_eq!(
            format(r#"application/octet-stream;name="../wind.png""#),
            Some((0, Kind::File(None)))
        );
        assert_eq!(
            ["text/html", "text/plain;charset=UTF-8", "text/plain"]
                .into_iter()
                .filter_map(format)
                .min_by_key(|(rank, _)| *rank),
            Some((5, Kind::Text))
        );
        assert_eq!(format("chromium/x-empty-drag-data"), None);
    }

    #[test]
    fn browser_links_take_the_address_before_the_title() {
        let url = "https://example.org/shore?q=%E5%B2%B8";
        let text = format!("{url}\r\nA title · 岸");

        assert_eq!(browser_link(text.as_bytes()).unwrap()["clipboard_text"], url);

        let utf16: Vec<_> = text.encode_utf16().flat_map(u16::to_le_bytes).collect();

        assert_eq!(browser_link(&utf16).unwrap()["clipboard_text"], url);

        assert!(browser_link(b"javascript:alert(0)\nUnsafe link").is_err());
    }
}

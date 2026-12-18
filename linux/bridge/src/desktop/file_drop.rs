//! The private display only supplies a bounded list of local file URLs. File
//! contents travel through the ordinary asynchronous island copy worker.
use super::Desktop;
use godot::prelude::*;
use std::{
    io::{ErrorKind, Read},
    os::{fd::AsRawFd, unix::net::UnixStream},
    time::{Duration, Instant},
};
use url::Url;

const LIMIT: usize = 64 * 1024;
const MAX_FILES: usize = 64;
const LEFT: i32 = 0x110;

pub(super) struct Transfer {
    slot: i64,
    reader: UnixStream,
    bytes: Vec<u8>,
    started: Instant,
}

impl Transfer {
    // None while the app is still writing. Never return a truncated list.
    fn read(&mut self) -> Option<Vec<String>> {
        let mut chunk = [0; 8192];
        while self.started.elapsed() < Duration::from_secs(5) {
            match self.reader.read(&mut chunk) {
                Ok(0) => return Some(paths(&self.bytes)),
                Ok(n) if self.bytes.len() + n <= LIMIT => self.bytes.extend_from_slice(&chunk[..n]),
                Err(e) if e.kind() == ErrorKind::WouldBlock => return None,
                Err(e) if e.kind() == ErrorKind::Interrupted => continue,
                _ => break,
            }
        }
        Some(vec![])
    }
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
        if line.chars().any(char::is_control)
            || !line
                .get(..6)
                .is_some_and(|s| s.eq_ignore_ascii_case("file:/"))
        {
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
    pub(crate) fn drag_file(&mut self, slot: i64, release: bool) -> bool {
        if self.picker.is_some() || self.incoming_drop.is_some() {
            return false;
        }
        let Some(c) = self.input(slot) else {
            return false;
        };
        let Some(api) = c.api.cursor.as_ref() else {
            return false;
        };
        let (Some(accept), Some(_)) = (api.drag_file, api.drag_finish) else {
            return false;
        };
        if !c.buttons.contains(&LEFT) {
            return false;
        }
        // SAFETY: the client is the active mapped view on the dispatch
        // thread. A negative fd only negotiates a copy, even on release.
        if unsafe { accept(c.server, -1) } == 0 {
            return false;
        }
        if !release {
            return true;
        }
        let Ok((reader, writer)) = UnixStream::pair() else {
            return false;
        };
        if reader.set_nonblocking(true).is_err() {
            return false;
        }
        // SAFETY: the library duplicates the borrowed fd before returning.
        // Match the original press exactly once, including for iconless drags.
        unsafe {
            if accept(c.server, writer.as_raw_fd()) == 0 {
                return false;
            }
            c.buttons.remove(&LEFT);
            (c.api.button)(c.server, LEFT, 0);
        }
        self.incoming_drop = Some(Transfer {
            slot,
            reader,
            bytes: Vec::new(),
            started: Instant::now(),
        });
        true
    }

    pub(crate) fn poll_file_drop(&mut self) -> Variant {
        let mut names = PackedStringArray::new();
        let Some(transfer) = self.incoming_drop.as_mut() else {
            return names.to_variant();
        };
        let Some(files) = transfer.read() else {
            return Variant::nil();
        };
        let slot = transfer.slot;
        self.incoming_drop = None;
        if let Some(c) = self.client(slot)
            && let Some(finish) = c.api.cursor.as_ref().and_then(|api| api.drag_finish)
        {
            // SAFETY: no compositor pointer is retained across frames. A new
            // drag or a vanished source invalidates the compositor-side flag.
            unsafe { finish(c.server) }
        }
        for path in files {
            names.push(&GString::from(path.as_str()));
        }
        names.to_variant()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn copy_local_uris_only() {
        assert_eq!(paths(b"# hello\r\nfile:///tmp/a%20b%23%2B.mp4\r\nfile://localhost/tmp/%E2%9B%B5.svg\nfile:///tmp/a%20b%23%2B.mp4\n"),
            ["/tmp/a b#+.mp4", "/tmp/⛵.svg"]);
        assert_eq!(
            paths(b"copy\nfile:///home/me/proposal.md\n"),
            ["/home/me/proposal.md"]
        );
        assert!(paths(b"https://site\nfile://other/tmp/remote\n/tmp/plain\nfile:relative\nfile:///tmp/file%00.mp4\nfile:///tmp/a?b\n").is_empty());
        assert!(
            paths(
                (0..65)
                    .map(|i| format!("file:///tmp/{i}\n"))
                    .collect::<String>()
                    .as_bytes()
            )
            .is_empty()
        );
    }

    #[test]
    fn never_import_a_partial_transfer() {
        let (reader, mut writer) = UnixStream::pair().unwrap();
        reader.set_nonblocking(true).unwrap();
        let mut pending = Transfer {
            slot: 1,
            reader,
            bytes: vec![],
            started: Instant::now(),
        };
        writer.write_all(b"file:///tmp/clip").unwrap();
        assert_eq!(pending.read(), None);
        writer.write_all(b".mp4\r\n").unwrap();
        drop(writer);
        assert_eq!(pending.read(), Some(vec!["/tmp/clip.mp4".into()]));
    }

    #[test]
    fn discard_oversized_or_expired_offers() {
        let (reader, mut writer) = UnixStream::pair().unwrap();
        reader.set_nonblocking(true).unwrap();
        let mut pending = Transfer {
            slot: 1,
            reader,
            bytes: vec![b'#'; LIMIT],
            started: Instant::now(),
        };
        writer.write_all(b"\nfile:///tmp/clip.mp4\n").unwrap();
        assert_eq!(pending.read(), Some(vec![]));
        pending.bytes = b"file:///tmp/half".to_vec();
        pending.started = Instant::now() - Duration::from_secs(6);
        assert_eq!(pending.read(), Some(vec![]));
    }
}

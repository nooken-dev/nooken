//! v1 is an uncompressed stream. All integers are little-endian.
//!
//! Header  magic, local timestamp (19 ASCII bytes), save-path hash, record count (u32)
//! Record  type (u8), UTF-8 path length (u16), payload length (u64), path,
//!         file bytes followed by their BLAKE3 hash (files only)
//! Trailer BLAKE3 of every preceding byte
//!
//! No filesystem attributes, link records, decoded sizes, offsets or executable
//! actions come from the archive. Verification computes the only offsets used.
use crate::{
    names::{MAX_ENTRIES, MAX_PATH, Names},
    win,
};
use anyhow::{Context, Result, ensure};
use blake3::{Hash, Hasher};
use std::{
    fs::File,
    io::{self, BufReader, BufWriter, Read, Seek, Write},
    path::Path,
    time::{Duration, Instant},
};

const MAGIC: &[u8] = b"Puffin Bay Backup\x1a\0\x01";
const BUFFER: usize = 256 * 1024;
pub const HEADER: usize = MAGIC.len() + 19 + 32 + 4;

#[derive(Debug, PartialEq, Eq, Clone)]
pub struct Entry {
    pub name: String,
    pub directory: bool,
    pub bytes: u64,
}

pub struct Part {
    pub entry: Entry,
    pub offset: u64,
    pub hash: Option<Hash>,
}

pub struct Verified {
    pub parts: Vec<Part>,
    pub stamp: String,
    pub profile: Hash,
    pub digest: Hash,
    pub bytes: u64,
}

pub fn profile_tag(path: &Path) -> Hash {
    let path = path.to_string_lossy().replace('/', "\\").to_lowercase();
    blake3::hash(path.as_bytes())
}

struct Track<T> {
    inner: T,
    hash: Hasher,
    count: u64,
}
impl<T> Track<T> {
    fn new(inner: T) -> Self {
        Self {
            inner,
            hash: Hasher::new(),
            count: 0,
        }
    }
    fn track(&mut self, bytes: &[u8]) {
        self.hash.update(bytes);
        self.count += bytes.len() as u64;
    }
}
impl<T: Read> Read for Track<T> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let n = self.inner.read(buf)?;
        self.track(&buf[..n]);
        Ok(n)
    }
}
impl<T: Write> Write for Track<T> {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        let n = self.inner.write(buf)?;
        self.track(&buf[..n]);
        Ok(n)
    }
    fn flush(&mut self) -> io::Result<()> {
        self.inner.flush()
    }
}

/// Stream both large movies and tiny settings files through the same buffer.
pub struct Copier {
    buffer: Vec<u8>,
    total: u64,
    last: Instant,
    phase: &'static str,
}
impl Copier {
    pub fn new(phase: &'static str) -> Self {
        Self {
            buffer: vec![0; BUFFER],
            total: 0,
            last: Instant::now(),
            phase,
        }
    }
    pub fn transfer(
        &mut self,
        from: &mut impl Read,
        to: &mut impl Write,
        mut bytes: u64,
    ) -> Result<Hash> {
        let mut digest = Hasher::new();
        while bytes > 0 {
            let n = bytes.min(BUFFER as u64) as usize;
            let chunk = &mut self.buffer[..n];
            from.read_exact(chunk)?;
            digest.update(chunk);
            to.write_all(chunk)?;
            bytes -= n as u64;
            self.total += n as u64;
            if self.last.elapsed() >= Duration::from_secs(3) {
                eprintln!(
                    "{}  {} MiB processed",
                    self.phase,
                    self.total / (1024 * 1024)
                );
                self.last = Instant::now();
            }
        }
        Ok(digest.finalize())
    }
}

pub fn storage_needed<'a>(entries: impl Iterator<Item = &'a Entry>) -> Result<u64> {
    let mut size = (HEADER + 32) as u64;
    for e in entries {
        let overhead = 11 + e.name.len() as u64 + if e.directory { 0 } else { 32 };
        size = size
            .checked_add(overhead)
            .and_then(|v| v.checked_add(e.bytes))
            .context("Backup too large.")?;
    }
    Ok(size)
}

/// The input list is the already checked inventory. We verify the output from
/// disk before publication, including the same allowlist and exact sizes.
pub fn write<'a, I>(
    file: &mut File,
    profile: Hash,
    entries: I,
    mut open: impl FnMut(&Entry) -> Result<File>,
) -> Result<Hash>
where
    I: ExactSizeIterator<Item = &'a Entry>,
{
    let mut out = Track::new(BufWriter::new(file));
    out.write_all(MAGIC)?;
    out.write_all(win::local_stamp().as_bytes())?;
    out.write_all(profile.as_bytes())?;
    out.write_all(&u32::try_from(entries.len())?.to_le_bytes())?;
    let mut copier = Copier::new("Copying");
    for item in entries {
        out.write_all(&[u8::from(item.directory)])?;
        out.write_all(&u16::try_from(item.name.len())?.to_le_bytes())?;
        out.write_all(&item.bytes.to_le_bytes())?;
        out.write_all(item.name.as_bytes())?;
        if !item.directory {
            let mut src = open(item)?;
            let hash = copier
                .transfer(&mut src, &mut out, item.bytes)
                .with_context(|| format!("Failed to copy {:?}.", item.name))?;
            out.write_all(hash.as_bytes())?;
        }
    }
    let digest = out.hash.finalize();
    out.inner.write_all(digest.as_bytes())?;
    out.flush()?;
    Ok(digest)
}

fn read<const N: usize>(src: &mut impl Read) -> Result<[u8; N]> {
    let mut bytes = [0u8; N];
    src.read_exact(&mut bytes)
        .context("Backup is incomplete.")?;
    Ok(bytes)
}

pub fn verify(file: &mut File) -> Result<Verified> {
    let len = file.metadata()?.len();
    file.rewind()?;
    let mut src = Track::new(BufReader::new(file));
    ensure!(
        read::<{ MAGIC.len() }>(&mut src)? == MAGIC,
        "Choose a supported Puffin Bay backup."
    );
    let stamp = String::from_utf8(read::<19>(&mut src)?.to_vec())?;
    ensure!(
        stamp
            .bytes()
            .zip(b"0000-00-00 00-00-00")
            .all(|(b, &expected)| if expected == b'0' {
                b.is_ascii_digit()
            } else {
                b == expected
            }),
        "Invalid backup timestamp."
    );
    let profile = Hash::from_bytes(read(&mut src)?);
    let count = u32::from_le_bytes(read(&mut src)?) as usize;
    ensure!(
        (1..=MAX_ENTRIES).contains(&count),
        "Invalid backup record count."
    );
    let mut parts = Vec::new();
    let mut names = Names::default();
    let mut copier = Copier::new("Checking backup");
    for _ in 0..count {
        let kind = read::<1>(&mut src)?[0];
        let directory = kind == 1;
        let length = u16::from_le_bytes(read(&mut src)?) as usize;
        let bytes = u64::from_le_bytes(read(&mut src)?);
        ensure!(
            kind <= 1 && (1..=MAX_PATH).contains(&length) && (!directory || bytes == 0),
            "Invalid backup record."
        );
        let mut name = vec![0; length];
        src.read_exact(&mut name)?;
        let name = String::from_utf8(name)?;
        names.admit(&name, directory)?;
        let offset = src.count;
        ensure!(
            bytes <= len.saturating_sub(offset),
            "Truncated file {name:?}."
        );
        let hash = if directory {
            None
        } else {
            let result = copier.transfer(&mut src, &mut io::sink(), bytes)?;
            ensure!(
                read::<32>(&mut src)? == *result.as_bytes(),
                "Checksum failed for {name:?}."
            );
            Some(result)
        };
        parts.push(Part {
            entry: Entry {
                name,
                directory,
                bytes,
            },
            offset,
            hash,
        });
    }
    names.finish()?;
    let digest = src.hash.finalize();
    ensure!(
        src.count.checked_add(32) == Some(len) && read::<32>(&mut src.inner)? == *digest.as_bytes(),
        "Backup checksum or length mismatch."
    );
    Ok(Verified {
        parts,
        stamp,
        profile,
        digest,
        bytes: copier.total,
    })
}

//! Handle-based I/O for local Windows volumes. Callers keep the parent guards
//! alive while opening children. Never traverse a reparse point or drop a handle
//! to promote an unchecked file by name.
use crate::names;
use anyhow::{Context, Result, ensure};
use std::{
    fs::{File, OpenOptions},
    io,
    mem::{offset_of, size_of},
    os::windows::{ffi::OsStrExt, fs::OpenOptionsExt, io::AsRawHandle},
    path::Path,
    ptr,
};
use windows_sys::Win32::{
    Foundation::SYSTEMTIME,
    Storage::FileSystem::*,
    System::{
        SystemInformation::GetLocalTime,
        WindowsProgramming::{DRIVE_FIXED, DRIVE_REMOVABLE},
    },
};

#[derive(Debug, Clone, Copy, Eq, PartialEq)]
pub struct Id(u32, u32, u32);

#[derive(Debug, Clone, Copy, Eq, PartialEq)]
pub struct Stamp {
    pub id: Id,
    pub bytes: u64,
    modified: u64,
}

pub fn stamp(file: &File, directory: bool) -> Result<Stamp> {
    let mut info = BY_HANDLE_FILE_INFORMATION::default();
    // SAFETY: file remains locked in this scope and info is writable.
    if unsafe { GetFileInformationByHandle(file.as_raw_handle(), &mut info) } == 0 {
        return Err(io::Error::last_os_error().into());
    }
    let attr = info.dwFileAttributes;
    ensure!(
        attr & FILE_ATTRIBUTE_REPARSE_POINT == 0,
        "Links, mount points and cloud placeholders are not supported."
    );
    ensure!(
        (attr & FILE_ATTRIBUTE_DIRECTORY != 0) == directory,
        "A file changed type."
    );
    ensure!(
        directory || info.nNumberOfLinks == 1,
        "Hard-linked files are not supported."
    );
    Ok(Stamp {
        id: Id(
            info.dwVolumeSerialNumber,
            info.nFileIndexHigh,
            info.nFileIndexLow,
        ),
        bytes: (u64::from(info.nFileSizeHigh) << 32) | u64::from(info.nFileSizeLow),
        modified: (u64::from(info.ftLastWriteTime.dwHighDateTime) << 32)
            | u64::from(info.ftLastWriteTime.dwLowDateTime),
    })
}

pub fn directory(path: &Path, movable: bool) -> Result<File> {
    checked_directory(path, movable, FILE_SHARE_READ)
}

/// Windows needs write sharing on the parent for a no-replace child rename.
/// Its transfer file or lock remains in that directory until publication.
pub fn container(path: &Path) -> Result<File> {
    checked_directory(path, false, FILE_SHARE_READ | FILE_SHARE_WRITE)
}

fn checked_directory(path: &Path, movable: bool, share: u32) -> Result<File> {
    let opened = OpenOptions::new()
        .access_mode(FILE_LIST_DIRECTORY | FILE_READ_ATTRIBUTES | if movable { DELETE } else { 0 })
        // Deny delete sharing so the directory cannot be renamed under us.
        .share_mode(share)
        .custom_flags(FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT)
        .open(path)
        .with_context(|| format!("Cannot open directory {}.", path.display()))?;
    stamp(&opened, true).with_context(|| format!("Cannot use directory {}.", path.display()))?;
    Ok(opened)
}

pub fn pin(path: &Path) -> Result<Vec<File>> {
    names::absolute(path)?;
    let mut chain = path.ancestors().collect::<Vec<_>>();
    chain.reverse();
    let drive = wide(chain[0]);
    // SAFETY: drive is an absolute, NUL terminated drive root.
    ensure!(
        matches!(
            unsafe { GetDriveTypeW(drive.as_ptr()) },
            DRIVE_FIXED | DRIVE_REMOVABLE
        ),
        "Choose a local drive or a private removable drive."
    );
    chain.into_iter().map(container).collect()
}

pub fn input(path: &Path) -> Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_READ)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_SEQUENTIAL_SCAN)
        .open(path)
        .with_context(|| format!("Cannot read {}. Close other writers.", path.display()))?;
    stamp(&file, false).with_context(|| format!("Cannot include {}.", path.display()))?;
    Ok(file)
}

pub fn output(path: &Path) -> Result<File> {
    let file = OpenOptions::new()
        .access_mode(FILE_GENERIC_READ | FILE_GENERIC_WRITE | DELETE)
        .create_new(true)
        .write(true)
        .share_mode(0)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_SEQUENTIAL_SCAN)
        .open(path)
        .with_context(|| format!("Cannot create a new file at {}.", path.display()))?;
    stamp(&file, false)?;
    Ok(file)
}

pub fn lock(path: &Path) -> Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(path)
        .with_context(|| format!("Cannot open the transfer lock at {}.", path.display()))?;
    stamp(&file, false)?;
    file.try_lock()
        .context("Please close Puffin Bay and wait for any other backup to finish.")?;
    Ok(file)
}

fn wide(path: &Path) -> Vec<u16> {
    path.as_os_str()
        .encode_wide()
        .map(|ch| if ch == 47 { 92 } else { ch })
        .chain([0])
        .collect()
}

/// Rename this exact open handle. The kernel checks for an existing target at
/// the instant of the move. ReplaceIfExists and all rename flags stay zero.
pub fn publish(file: &File, destination: &Path) -> Result<()> {
    names::absolute(destination)?;
    let name = wide(destination);
    ensure!(name.len() <= 32_767, "The destination path is too long.");
    let bytes = size_of::<FILE_RENAME_INFO>() + name.len() * 2;
    let mut storage = vec![0u64; bytes.div_ceil(8)];
    let info = storage.as_mut_ptr().cast::<FILE_RENAME_INFO>();
    // SAFETY: the buffer is aligned for FILE_RENAME_INFO and sized for the
    // entire variable-length UTF-16 field, including a NUL for compatibility.
    let success = unsafe {
        (*info).FileNameLength = ((name.len() - 1) * 2) as u32;
        let start = info
            .cast::<u8>()
            .add(offset_of!(FILE_RENAME_INFO, FileName))
            .cast::<u16>();
        ptr::copy_nonoverlapping(name.as_ptr(), start, name.len());
        SetFileInformationByHandle(
            file.as_raw_handle(),
            FileRenameInfo,
            info.cast(),
            bytes as u32,
        )
    };
    if success == 0 {
        return Err(io::Error::last_os_error()).with_context(|| {
            format!(
                "Could not publish to {}. Existing files are never replaced.",
                destination.display()
            )
        });
    }
    Ok(())
}

/// Only called with the exclusively held handle of our own new partial archive.
pub fn discard_partial(file: &File) -> Result<()> {
    let info = FILE_DISPOSITION_INFO { DeleteFile: true };
    // SAFETY: the file is live and the fixed-size input outlives the call.
    let ok = unsafe {
        SetFileInformationByHandle(
            file.as_raw_handle(),
            FileDispositionInfo,
            (&raw const info).cast(),
            size_of::<FILE_DISPOSITION_INFO>() as u32,
        )
    };
    if ok == 0 {
        return Err(io::Error::last_os_error().into());
    }
    Ok(())
}

pub fn check_space(path: &Path, needed: u64) -> Result<()> {
    let path = wide(path);
    let mut free = 0;
    // SAFETY: the NUL terminated directory and writable result live through this call.
    let ok =
        unsafe { GetDiskFreeSpaceExW(path.as_ptr(), &mut free, ptr::null_mut(), ptr::null_mut()) };
    if ok == 0 {
        return Err(io::Error::last_os_error().into());
    }
    ensure!(
        free >= needed,
        "The selected disk needs at least {needed} free bytes. It has {free}."
    );
    Ok(())
}

pub fn local_stamp() -> String {
    let mut clock = SYSTEMTIME::default();
    // SAFETY: clock is a writable SYSTEMTIME.
    unsafe {
        GetLocalTime(&mut clock);
    }
    format!(
        "{:04}-{:02}-{:02} {:02}-{:02}-{:02}",
        clock.wYear, clock.wMonth, clock.wDay, clock.wHour, clock.wMinute, clock.wSecond
    )
}

/// A substituted drive can start below the island directory, hiding that
/// ancestor from a drive-letter walk. Compare resolved NT device paths too.
pub fn contains(root: &File, folder: &File) -> Result<bool> {
    fn resolved(handle: &File) -> Result<String> {
        let mut buffer = vec![0u16; 32_768];
        // SAFETY: the live directory handle and the writable UTF-16 buffer
        // remain valid through the call. The length is measured in characters.
        let n = unsafe {
            GetFinalPathNameByHandleW(
                handle.as_raw_handle(),
                buffer.as_mut_ptr(),
                buffer.len() as u32,
                VOLUME_NAME_NT | FILE_NAME_NORMALIZED,
            )
        } as usize;
        if n == 0 {
            return Err(io::Error::last_os_error().into());
        }
        ensure!(n < buffer.len(), "The resolved file path is too long.");
        Ok(String::from_utf16(&buffer[..n])?
            .trim_end_matches('\\')
            .to_uppercase())
    }
    let base = resolved(root)?;
    let chosen = resolved(folder)?;
    Ok(chosen
        .strip_prefix(&base)
        .is_some_and(|rest| rest.is_empty() || rest.starts_with('\\')))
}

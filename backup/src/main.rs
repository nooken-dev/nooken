//! Puffin Bay's offline Windows backup utility. The live profile path is fixed,
//! independent of the archive, environment overrides or the working directory.
mod archive;
mod names;
mod ops;
mod tree;
mod win;

#[cfg(test)]
mod tests;

use anyhow::{Context, Result, bail, ensure};
use ops::OpenBackup;
use std::{
    env,
    ffi::{OsStr, OsString},
    io::{self, BufRead, IsTerminal, Read, Write},
    mem::size_of,
    os::windows::ffi::{OsStrExt, OsStringExt},
    path::{Path, PathBuf},
    process::ExitCode,
};
use windows_sys::Win32::UI::Controls::Dialogs::*;

const HELP: &str = r#"Puffin Bay backup for Windows

  PuffinBayBackup.exe
  PuffinBayBackup.exe backup  [C:\Private\Island.baybackup]
  PuffinBayBackup.exe verify  [C:\Private\Island.baybackup]
  PuffinBayBackup.exe restore [C:\Private\Island.baybackup]

With no arguments, create a backup. Omit the path for the Windows file picker.
Choose a new .baybackup name on a private local drive. Close the game first.
Verify only reads the selected backup. Restore always requires typed approval
at an interactive console and preserves the previous island in a new folder.
Use the same PC and Windows account. Backups are unencrypted."#;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Action {
    Backup,
    Verify,
    Restore,
}

impl Action {
    fn parse(value: &OsStr) -> Result<Self> {
        match value.to_str() {
            Some("backup") => Ok(Self::Backup),
            Some("verify") => Ok(Self::Verify),
            Some("restore") => Ok(Self::Restore),
            _ => bail!("Unknown command.\n\n{HELP}"),
        }
    }
}

fn choose(action: Action, folder: Option<&Path>) -> Result<Option<PathBuf>> {
    let mut path = vec![0u16; 32_768];
    if action == Action::Backup {
        let filename = format!("Puffin Bay {}.baybackup", win::local_stamp());
        let default = folder.unwrap_or_else(|| Path::new("")).join(filename);
        for (dst, ch) in path.iter_mut().zip(default.as_os_str().encode_wide()) {
            *dst = ch;
        }
    }
    let encoded = |s: &str| s.encode_utf16().chain([0]).collect::<Vec<_>>();
    let filter = encoded("Puffin Bay backup (*.baybackup)\0*.baybackup\0");
    let extension = encoded("baybackup");
    let title = encoded(match action {
        Action::Backup => "Unencrypted Puffin Bay backup - choose private storage",
        Action::Verify => "Verify a Puffin Bay backup",
        Action::Restore => "Choose a trusted Puffin Bay backup to inspect",
    });
    let initial_folder =
        folder.map(|dir| dir.as_os_str().encode_wide().chain([0]).collect::<Vec<_>>());
    let mut dialog = OPENFILENAMEW {
        lStructSize: size_of::<OPENFILENAMEW>() as u32,
        lpstrFilter: filter.as_ptr(),
        nFilterIndex: 1,
        lpstrInitialDir: initial_folder
            .as_ref()
            .map_or(std::ptr::null(), |dir| dir.as_ptr()),
        lpstrDefExt: extension.as_ptr(),
        lpstrTitle: title.as_ptr(),
        lpstrFile: path.as_mut_ptr(),
        nMaxFile: path.len() as u32,
        Flags: OFN_EXPLORER
            | OFN_HIDEREADONLY
            | OFN_NOCHANGEDIR
            | OFN_DONTADDTORECENT
            | OFN_PATHMUSTEXIST
            | OFN_NODEREFERENCELINKS
            | OFN_NOTESTFILECREATE
            | if action == Action::Backup {
                0
            } else {
                OFN_FILEMUSTEXIST
            },
        ..Default::default()
    };
    // SAFETY: the filename buffer and dialog strings outlive the call, and
    // nMaxFile exactly bounds the UTF-16 output array.
    let ok = unsafe {
        if action == Action::Backup {
            GetSaveFileNameW(&mut dialog)
        } else {
            GetOpenFileNameW(&mut dialog)
        }
    };
    if ok == 0 {
        // SAFETY: read thread-local failure status immediately after the dialog.
        let error = unsafe { CommDlgExtendedError() };
        ensure!(
            error == 0,
            "Windows picker error {error}. Use an absolute file path at the console."
        );
        return Ok(None);
    }
    let n = path
        .iter()
        .position(|&ch| ch == 0)
        .context("The selected path is too long.")?;
    Ok(Some(PathBuf::from(OsString::from_wide(&path[..n]))))
}

fn profile() -> Result<PathBuf> {
    Ok(dirs::data_dir()
        .context("Windows could not locate your roaming data folder.")?
        .join("GameOS")
        .join("Puffin Bay"))
}

fn describe(data: &archive::Verified) {
    let files = data.parts.iter().filter(|p| !p.entry.directory).count();
    println!("\nVerified  {files} files, {} bytes", data.bytes);
    println!(
        "Created   {} {} local time",
        &data.stamp[..10],
        data.stamp[11..].replace('-', ":")
    );
    println!("BLAKE3    {}", data.digest.to_hex());
}

fn launched_from_game(args: &[OsString]) -> bool {
    args.first().is_some_and(|arg| arg == "--from-game")
}

fn run(args: &[OsString]) -> Result<()> {
    let from_game = launched_from_game(args);
    let args = &args[usize::from(from_game)..];
    if args.len() == 1 && matches!(args[0].to_str(), Some("--help" | "-h" | "/?")) {
        println!("{HELP}");
        return Ok(());
    }
    ensure!(args.len() <= 2, "{HELP}");
    let action = args
        .first()
        .map(|arg| Action::parse(arg))
        .transpose()?
        .unwrap_or(Action::Backup);
    match action {
        Action::Backup => println!("Puffin Bay  /  Back up your island"),
        Action::Verify => println!("Puffin Bay  /  Check a backup"),
        Action::Restore => println!("Puffin Bay  /  Restore your island"),
    }
    if action != Action::Verify {
        println!("\nClose Puffin Bay and any editors working on island files.");
        println!("Includes your island, managed files and versions, designs, local work corners,");
        println!("settings, bookmarks, browser history, chats, tasks and device bindings.");
        println!("Linked folders, Windows credentials, website sign-ins and caches stay separate.");
        println!("\nBackups are unencrypted. Anyone with the file can read your private data.");
    }
    if action == Action::Backup {
        println!("Choose a new file on a private local drive, outside the island folder.\n");
    }
    let Some(path) = (match args.get(1) {
        Some(file) => Some(PathBuf::from(file)),
        None => {
            let folder = if from_game {
                let library = profile()?.with_file_name("Puffin Bay Backups");
                library.is_dir().then_some(library)
            } else {
                None
            };
            choose(action, folder.as_deref())?
        }
    }) else {
        println!("Cancelled. Nothing changed.");
        return Ok(());
    };
    if action == Action::Backup {
        println!("Copying the island and checking every file...");
        let result = ops::backup(&profile()?, &path)?;
        describe(&result);
        println!("\nBackup saved to {}", path.display());
        println!("Keep this file private. Run Restore.cmd to restore it on this PC.");
        return Ok(());
    }
    println!("\nChecking every file in {}...", path.display());
    let mut backup = OpenBackup::verify(&path)?;
    describe(&backup.checked);
    println!("Checksums verify the stored bytes. They do not identify the author.");
    if action == Action::Verify {
        return Ok(());
    }

    let root = profile()?;
    backup.check_profile(&root)?;
    println!("\nOnly restore trusted backups. Links, code and device settings will return.");
    println!("Restore destination  {}", root.display());
    println!("The current folder, including local browser data, will be moved intact to a");
    println!("separate rollback folder. You may need to sign in to websites again.");
    ensure!(
        io::stdin().is_terminal() && io::stdout().is_terminal(),
        "Restore requires a typed confirmation in an interactive console."
    );
    print!(
        "\nType {} to restore, or press Enter to cancel > ",
        backup.confirm()
    );
    io::stdout().flush()?;
    let mut typed = String::new();
    io::stdin().lock().take(128).read_line(&mut typed)?;
    let typed = typed.trim_end_matches(['\r', '\n']);
    if typed.is_empty() {
        println!("Cancelled. Nothing changed.");
        return Ok(());
    }
    let prior = backup.restore(&root, typed)?;
    println!("\nRestore complete. You can open Puffin Bay.");
    if let Some(path) = prior {
        println!("Your previous island is safe at {}", path.display());
    }
    Ok(())
}

fn main() -> ExitCode {
    let args = env::args_os().skip(1).collect::<Vec<_>>();
    let result = run(&args);
    if let Err(err) = &result {
        eprintln!("\nStopped. {err:#}");
    }
    // The game's console and double-clicked launches otherwise disappear immediately.
    let picker_launch = launched_from_game(&args)
        || args.is_empty()
        || (args.len() == 1 && Action::parse(&args[0]).is_ok());
    if picker_launch && io::stdin().is_terminal() && io::stdout().is_terminal() {
        print!("\nPress Enter to close > ");
        let _ = io::stdout().flush();
        let _ = io::stdin().read_line(&mut String::new());
    }
    if result.is_ok() {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}

//! Cargo-locked source checks for the native bridges and window management.

use std::env;
use std::fs::{self, File};
use std::io;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};

use bclippy::padding::RustSource;

/// Whether to report bridge formatting changes or apply them after validation.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Mode {
    /// Check the checkout without writing any files.
    Check,
    /// Apply bridge whitespace changes. Identifier changes require human review.
    Fix,
}

/// Collect source paths under an explicitly selected tree without following symlinks.
fn sources(directory: &Path, files: &mut Vec<PathBuf>) -> io::Result<()> {
    let entries = fs::read_dir(directory).map_err(|error| io::Error::other(format!("{}: {error}", directory.display())))?;
    for entry in entries {
        let entry = entry?;
        let kind = entry.file_type()?;
        let path = entry.path();
        if kind.is_dir() {
            sources(&path, files)?;
        } else if kind.is_file() && path.extension().is_some_and(|extension| extension == "rs") {
            files.push(path);
        }
    }
    Ok(())
}

/// Report every declaration using the original file's one-based line and column.
fn check_names(path: &Path) -> io::Result<bool> {
    let source = fs::read_to_string(path)?;
    let syntax = RustSource::parse(&source).map_err(io::Error::other)?;
    let violations = syntax.naming_violations();
    for violation in &violations {
        eprintln!(
            "{}:{}:{}: {} [bclippy::variable_names]",
            path.display(),
            violation.line,
            violation.column,
            violation.message
        );
    }
    Ok(violations.is_empty())
}

/// Feed one file through stdin so rustfmt never follows module paths or edits source in place.
/// Only compare the combined result because rustfmt can remove bclippy's inner padding.
fn bridge_changes(path: &Path) -> io::Result<Option<String>> {
    let output = Command::new("rustfmt")
        .args([
            "--edition",
            "2024",
            "--config-path",
            "platform/bridge/rustfmt.toml",
            "--emit",
            "stdout",
        ])
        .stdin(File::open(path)?)
        .output()?;
    if !output.status.success() {
        return Err(io::Error::other(String::from_utf8_lossy(&output.stderr)));
    }
    let formatted = String::from_utf8(output.stdout).map_err(io::Error::other)?;
    let padded = RustSource::parse(&formatted).map_err(io::Error::other)?.padded();
    Ok((fs::read_to_string(path)? != padded.source()).then(|| padded.source().to_owned()))
}

/// Run from the checkout root and fail before applying fixes if any input cannot be checked.
fn main() -> io::Result<ExitCode> {
    let mut arguments = env::args().skip(1);
    let mode = match (arguments.next().as_deref(), arguments.next()) {
        (None | Some("--check"), None) => Mode::Check,
        (Some("--fix"), None) => Mode::Fix,
        _ => return Err(io::Error::other("Usage: landside-rust-checks [--check | --fix]")),
    };

    let mut windows = vec![PathBuf::from("platform/linux/compositor/build.rs")];
    for directory in [
        "platform/window-manager/src",
        "platform/linux/desktop/outputs/src",
        "platform/linux/compositor/src",
        "platform/linux/compositor/share/src",
        "scripts/rust-checks/src",
        "tests/rust",
    ] {
        sources(Path::new(directory), &mut windows)?;
    }
    windows.sort();
    let mut valid = true;
    for path in &windows {
        valid &= check_names(path).map_err(|error| io::Error::other(format!("{}: {error}", path.display())))?;
    }

    let mut bridges = vec![
        PathBuf::from("platform/macos/claude.rs"),
        PathBuf::from("platform/macos/desktop.rs"),
    ];
    sources(Path::new("platform/bridge/src"), &mut bridges)?;
    sources(Path::new("platform/linux/bridge/src"), &mut bridges)?;
    bridges.sort();
    let mut changes = Vec::new();
    for path in &bridges {
        if let Some(formatted) = bridge_changes(path).map_err(|error| io::Error::other(format!("{}: {error}", path.display())))? {
            changes.push((path, formatted));
        }
    }

    println!(
        "Checked names in {} Rust files and formatting in {} bridge files.",
        windows.len(),
        bridges.len()
    );
    if !valid && mode == Mode::Fix {
        eprintln!("Resolve naming diagnostics before applying bridge formatting.");
        return Ok(ExitCode::FAILURE);
    }
    if !changes.is_empty() {
        if mode == Mode::Check {
            eprintln!("Run node scripts/format-bridge.mjs --fix to format:");
            for (path, _) in changes {
                eprintln!("{}", path.display());
            }
            return Ok(ExitCode::FAILURE);
        }
        for (path, formatted) in &changes {
            fs::write(path, formatted)?;
        }
        println!("Updated {} bridge files.", changes.len());
    }
    Ok(if valid { ExitCode::SUCCESS } else { ExitCode::FAILURE })
}

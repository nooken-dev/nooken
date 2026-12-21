//! Godot exposes host text and bitmaps, but not copied file lists. Read
//! only a file-list flavor on an explicit paste. Never treat plain text as a
//! filesystem command or accept "cut" as permission to remove the original.
use serde_json::{Value, json};

#[cfg(any(windows, target_os = "linux"))]
fn explorer() -> Result<Value, String> {
    // WSLg doesn't forward Explorer's CF_HDROP. Keep the command constant:
    // names (including quotes and newlines) cross the boundary only as JSON.
    #[cfg(target_os = "linux")]
    let mut command = {
        let mut cmd = std::process::Command::new("/usr/bin/timeout");
        cmd.args([
            "5",
            "/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe",
        ]);
        cmd
    };
    #[cfg(windows)]
    let mut command = std::process::Command::new("powershell.exe");
    let result = crate::jobs::hidden(&mut command)
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-WindowStyle",
            "Hidden",
            "-STA",
            "-Command",
            r#"
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName System.Windows.Forms
$items=[Windows.Forms.Clipboard]::GetFileDropList()
if ($items.Count -gt 64) { exit 64 }
ConvertTo-Json -InputObject @($items) -Compress
"#,
        ])
        .output()
        .map_err(|_| "Couldn't access the Windows clipboard.")?;
    if result.status.code() == Some(64) {
        return Err("Copy up to 64 files at a time.".into());
    }
    if !result.status.success() {
        return Err("Windows clipboard unavailable. Try copying again.".into());
    }
    let paths: Vec<String> =
        serde_json::from_slice(&result.stdout).map_err(|_| "Unreadable Explorer file list.")?;
    #[cfg(target_os = "linux")]
    let paths = paths
        .into_iter()
        .map(|path| {
            // Honor customized WSL mount roots and this distribution's own UNC paths.
            let output = std::process::Command::new("/usr/bin/wslpath")
                .args(["-u", &path])
                .output()
                .map_err(|_| "Couldn't translate a Windows file path.")?;
            let local = String::from_utf8(output.stdout).map_err(|_| "Invalid file name.")?;
            let local = local.trim_end_matches(['\n', '\r']);
            if !output.status.success() || !local.starts_with('/') || local.starts_with("//") {
                return Err("Copy files from a local disk or a mounted drive.");
            }
            Ok(local.to_owned())
        })
        .collect::<Result<Vec<_>, &str>>()?;
    Ok(json!({"paths":paths}))
}

pub(crate) fn read() -> Result<Value, String> {
    #[cfg(windows)]
    return explorer();

    #[cfg(target_os = "linux")]
    {
        if std::env::var_os("WSL_DISTRO_NAME").is_some() {
            return explorer();
        }
        // Native desktop file managers advertise URI lists separately from
        // their plain-text rendering. Bound both the read and its lifetime.
        use std::{
            io::Read,
            process::{Command, Stdio},
        };
        if let Ok(mut child) = Command::new("/usr/bin/timeout")
            .args([
                "3",
                "/usr/bin/wl-paste",
                "--no-newline",
                "--type",
                "text/uri-list",
            ])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            let mut bytes = Vec::new();
            let result = child
                .stdout
                .take()
                .unwrap()
                .take(65537)
                .read_to_end(&mut bytes);
            let status = child.wait();
            if bytes.len() > 65536 {
                return Err("Copy a smaller file list.".into());
            }
            if result.is_ok() && status.is_ok_and(|s| s.success()) && !bytes.is_empty() {
                return crate::desktop::paste::selection(&bytes);
            }
        }
    }
    #[cfg(not(windows))]
    Ok(json!({"paths":[]}))
}

//! Desktop app discovery and launch for the native bridge.
use serde_json::{Value, json};
use std::path::Path;

#[cfg(windows)]
use std::{
    path::PathBuf,
    process::{Command, Stdio},
};

#[cfg(windows)]
fn local_apps() -> PathBuf {
    dirs::data_local_dir().unwrap_or_default().join("Programs")
}

#[cfg(windows)]
fn known_app(candidates: &[&str]) -> Option<PathBuf> {
    candidates
        .iter()
        .map(|s| local_apps().join(s))
        .find(|p| p.is_absolute() && p.is_file())
}

#[cfg(windows)]
pub(crate) const T3_APPS: &[&str] = &["t3code/T3 Code.exe", "t3code/T3 Code (Nightly).exe", "t3code/T3 Code (Beta).exe"];

#[cfg(windows)]
fn t3() -> Option<PathBuf> {
    known_app(T3_APPS)
}

#[cfg(windows)]
fn editor() -> Option<PathBuf> {
    known_app(&["Zed/Zed.exe", "Microsoft VS Code/Code.exe"])
}

#[cfg(unix)]
pub fn installed() -> Value {
    // The legacy HWND desk is separate from the Wayland app picker.
    json!({"t3":false,"chrome":false,"edge":false,
           "wechat":false,"editor":null})
}

#[cfg(windows)]
pub fn installed() -> Value {
    json!({"t3":crate::t3::installed("t3").is_some(),
           "chrome":crate::t3::installed("chrome").is_some(),"edge":crate::t3::installed("edge").is_some(),
           "wechat":crate::t3::installed("wechat").is_some(),
           "editor":editor().and_then(|p|p.file_stem()?.to_str().map(String::from))})
}

#[cfg(unix)]
pub fn launch(_: &str, _: &Path) -> Result<Value, String> {
    Err("Use F8 to open apps on an island screen.".into())
}

#[cfg(windows)]
pub fn launch(app: &str, project: &Path) -> Result<Value, String> {
    let exe = match app {
        "t3" => t3().or_else(|| crate::t3::installed(app)),
        "editor" => editor(),
        _ => None,
    }
    .ok_or("This desktop app is not installed.")?;

    let mut command = Command::new(exe);

    if app == "editor" && project.is_absolute() && project.exists() {
        command.arg(project);
    }

    command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| e.to_string())?;
    Ok(json!({"launched":app}))
}

//! The background operations accepted by the native job queue.

use super::Context;
use crate::plugins::snapmaker::{model, printer, toolpath};

use serde_json::{Value, json};
use std::path::Path;

/// A native job classified at submission.
pub(super) enum Operation {
    /// Import the Windows clipboard's file list.
    #[cfg(feature = "godot")]
    ClipboardFiles,
    /// Resolve a local file association on a worker without launching the handler.
    #[cfg(all(target_os = "linux", feature = "godot"))]
    DesktopFileHandler,
    /// Query or change a native desktop setting.
    #[cfg(all(target_os = "linux", feature = "godot"))]
    System(crate::system::Job),
    /// Query or change Wi-Fi state.
    #[cfg(all(target_os = "linux", feature = "godot"))]
    Wifi,
    /// Query or change Bluetooth state.
    #[cfg(all(target_os = "linux", feature = "godot"))]
    Bluetooth,
    /// Run the Linux Tailscale integration.
    #[cfg(all(target_os = "linux", feature = "godot"))]
    Tailscale,
    /// Prepare a managed file for a plugin preview.
    PluginFilePreview,
    /// Process a 3D model.
    Model,
    /// Read or write tabular data.
    Table,
    /// Operate on a linked folder in a drawer.
    Drawer,
    /// Open a project's text file in the desktop editor.
    #[cfg(any(windows, target_os = "macos"))]
    OpenProjectText,
    /// Read or update browser bookmarks.
    Bookmarks,
    /// Query or control a Home Assistant device.
    Home,
    /// Preview a toolpath for printing.
    PrintToolpath,
    /// List suggested printers.
    PrinterSuggestions,
    /// Query the configured printer.
    Printer,
    /// Resolve the original wire name through the plugin and file dispatchers.
    Delegated,
}

impl Operation {
    /// Classifies a wire name once, leaving plugin and file commands to their respective dispatchers.
    pub(super) fn from_wire(name: &str) -> Self {
        match name {
            #[cfg(feature = "godot")]
            "clipboard_files" => Self::ClipboardFiles,
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "desktop_file_handler" => Self::DesktopFileHandler,
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "controls" => Self::System(crate::system::Job::Controls),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "accounts" => Self::System(crate::system::Job::Accounts),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "clock" => Self::System(crate::system::Job::Clock),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "tray" => Self::System(crate::system::Job::Tray),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "removable_drives" => Self::System(crate::system::Job::RemovableDrives),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "wifi" => Self::Wifi,
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "bluetooth" => Self::Bluetooth,
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "tailscale_cli" => Self::Tailscale,
            "plugin_file_preview" => Self::PluginFilePreview,
            "model" => Self::Model,
            "table" => Self::Table,
            "drawer" => Self::Drawer,
            #[cfg(any(windows, target_os = "macos"))]
            "open_project_text" => Self::OpenProjectText,
            "bookmarks" => Self::Bookmarks,
            "home" => Self::Home,
            "print_toolpath" => Self::PrintToolpath,
            "printer_suggestions" => Self::PrinterSuggestions,
            "printer" => Self::Printer,
            _ => Self::Delegated,
        }
    }

    /// Runs the selected operation in the worker with its original wire arguments.
    ///
    /// # Errors
    /// Returns validation, platform, and runtime failures from the selected service.
    pub(super) fn run(self, context: &Context, root: &Path, arguments: &Value) -> Result<Value, String> {
        match self {
            #[cfg(feature = "godot")]
            Self::ClipboardFiles => crate::clipboard_files::read(),

            #[cfg(all(target_os = "linux", feature = "godot"))]
            Self::DesktopFileHandler => {

                let path = arguments["path"].as_str().ok_or("Choose a local file.")?;

                Ok(json!({"chrome":crate::desktop::file_uses_chrome(path)}))

            }

            #[cfg(all(target_os = "linux", feature = "godot"))]
            Self::System(job) => job.run(arguments),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            Self::Wifi => crate::wireless::wifi::run(arguments),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            Self::Bluetooth => crate::wireless::bluetooth::run(arguments, context),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            Self::Tailscale => crate::tailscale::run(context, arguments),
            Self::PluginFilePreview => crate::files::plugin_preview(root, arguments),
            Self::Model => model::execute(root, arguments),
            Self::Table => crate::table::execute(context, root, arguments),
            Self::Drawer => crate::drawer::execute(context, root, arguments),
            #[cfg(any(windows, target_os = "macos"))]
            Self::OpenProjectText => open_project_text(root, arguments),
            Self::Bookmarks => crate::bookmarks::execute(arguments),
            #[cfg(any(windows, target_os = "linux"))]
            Self::Home => crate::plugins::home_assistant::execute(context, root, arguments),
            #[cfg(not(any(windows, target_os = "linux")))]
            Self::Home => Err("Home Assistant pairing requires the Windows or Linux version.".into()),
            Self::PrintToolpath => toolpath::execute(context, root, arguments),
            Self::PrinterSuggestions => Ok(json!({"printers": printer::known()})),
            Self::Printer => printer::query(root, arguments["host"].as_str().unwrap_or("")),
            Self::Delegated => delegated(context, root, arguments),
        }
    }
}

/// Opens an existing project text file in the configured desktop editor.
///
/// # Errors
/// Returns an error if the path is inaccessible, unsupported, or the editor fails to launch.
#[cfg(any(windows, target_os = "macos"))]
fn open_project_text(root: &Path, arguments: &Value) -> Result<Value, String> {
    let path = crate::files::project_path(root, arguments, false)?;
    let name = path.file_name().and_then(|name| name.to_str()).unwrap_or("");

    if !crate::files::text_file(name) {
        return Err("Choose a text or source file.".into());
    }

    #[cfg(windows)]
    {
        crate::host_apps::launch("editor", &path)
    }

    #[cfg(target_os = "macos")]
    {
        std::process::Command::new("/usr/bin/open")
            .args(["-a", "Visual Studio Code"])
            .arg(path)
            .spawn()
            .map(|_| json!({"launched":"editor"}))
            .map_err(|error| error.to_string())
    }
}

/// Passes extension names through the plugin dispatcher before trying built-in file operations.
///
/// # Errors
/// Returns an error if neither dispatcher recognizes the name or the selected operation fails.
fn delegated(context: &Context, root: &Path, arguments: &Value) -> Result<Value, String> {
    crate::plugins::job(&context.wire_name, root, arguments)
        .unwrap_or_else(|| crate::files::execute(context, root, &context.wire_name, arguments))
}

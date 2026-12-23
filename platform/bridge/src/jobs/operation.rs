//! The background operations accepted by the native job queue.

use super::{Context, folder};

use crate::{
    codex,
    plugins::snapmaker::{model, printer, toolpath},
};

use serde_json::{Value, json};
use std::path::Path;

/// An incoming name selects either an answer or work for a new worker.
pub(super) enum Request {
    /// Deliver an answer to a pending tool question on an existing worker.
    Answer,
    /// Prepare and submit a background operation.
    Run(Operation),
}

impl Request {
    /// Classifies a wire name once, leaving plugin and file commands to their respective dispatchers.
    pub(super) fn from_wire(name: &str) -> Self {
        let operation = match name {
            "codex_answer" => return Self::Answer,
            "codex" => Operation::Agent(Agent::Codex),
            "claude" => Operation::Agent(Agent::Claude),
            #[cfg(unix)]
            "claude_sessions" => Operation::ClaudeSessions,
            #[cfg(unix)]
            "claude_history" => Operation::ClaudeHistory,
            "models" => Operation::Models,
            #[cfg(feature = "godot")]
            "clipboard_files" => Operation::ClipboardFiles,
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "desktop_file_handler" => Operation::DesktopFileHandler,
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "controls" => Operation::System(crate::system::Job::Controls),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "accounts" => Operation::System(crate::system::Job::Accounts),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "clock" => Operation::System(crate::system::Job::Clock),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "tray" => Operation::System(crate::system::Job::Tray),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "removable_drives" => Operation::System(crate::system::Job::RemovableDrives),
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "wifi" => Operation::Wifi,
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "bluetooth" => Operation::Bluetooth,
            #[cfg(all(target_os = "linux", feature = "godot"))]
            "tailscale_cli" => Operation::Tailscale,
            "plugin_file_preview" => Operation::PluginFilePreview,
            "model" => Operation::Model,
            "table" => Operation::Table,
            "drawer" => Operation::Drawer,
            #[cfg(any(windows, target_os = "macos"))]
            "open_project_text" => Operation::OpenProjectText,
            "bookmarks" => Operation::Bookmarks,
            "home" => Operation::Home,
            "print_toolpath" => Operation::PrintToolpath,
            "printer_suggestions" => Operation::PrinterSuggestions,
            "printer" => Operation::Printer,
            _ => Operation::Delegated,
        };

        Self::Run(operation)
    }
}

/// The backend of a conversational turn.
pub(super) enum Agent {
    /// A Codex app-server turn.
    Codex,
    /// A Claude CLI turn.
    Claude,
}

/// A native job classified at submission.
pub(super) enum Operation {
    /// Run a conversation turn in a checked project scope.
    Agent(Agent),
    /// List Claude sessions in the current profile.
    #[cfg(unix)]
    ClaudeSessions,
    /// Read a named Claude conversation.
    #[cfg(unix)]
    ClaudeHistory,
    /// List available Codex models.
    Models,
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
    /// Returns whether submission needs an exclusive conversation scope.
    pub(super) fn is_agent_turn(&self) -> bool {
        matches!(self, Self::Agent(_))
    }

    /// Runs the selected operation in the worker with its original wire arguments.
    ///
    /// # Errors
    /// Returns validation, platform, and runtime failures from the selected service.
    pub(super) fn run(self, context: &Context, root: &Path, arguments: &Value) -> Result<Value, String> {
        match self {
            Self::Agent(Agent::Codex) => codex::run(context, root, &folder(root, arguments)?, arguments),
            #[cfg(unix)]
            Self::Agent(Agent::Claude) => run_claude(context, root, arguments),
            #[cfg(not(unix))]
            Self::Agent(Agent::Claude) => delegated(context, root, arguments),
            #[cfg(unix)]
            Self::ClaudeSessions => crate::claude_history::list(&crate::claude::profile()?),
            #[cfg(unix)]
            Self::ClaudeHistory => crate::claude_history::read(
                &crate::claude::profile()?,
                arguments["thread"].as_str().ok_or("Choose a Claude session.")?,
            ),
            Self::Models => codex::models(context, &folder(root, arguments)?),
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
        codex::launch("editor", &path)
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

/// Runs a Claude turn in its project and checks the scope of external sessions.
///
/// # Errors
/// Returns an error for missing project or conversation data, inadmissible edits,
/// and CLI runtime failures.
#[cfg(unix)]
fn run_claude(context: &Context, root: &Path, arguments: &Value) -> Result<Value, String> {
    let project = folder(root, arguments)?;

    if arguments["external"].as_bool() == Some(true) {

        let identifier = arguments["thread"]
            .as_str()
            .filter(|thread| !thread.is_empty())
            .or_else(|| arguments["fork"].as_str())
            .ok_or("Choose an existing Claude session.")?;
        let original = crate::claude_history::folder(&crate::claude::profile()?, identifier)?;

        if original.canonicalize().ok() != project.canonicalize().ok() || arguments["edit"] == true {
            return Err("Open the original project to edit files in this chat.".into());
        }

    }

    crate::claude_turn::run(context, root, &project, arguments)
}

/// Passes extension names through the plugin dispatcher before trying built-in file operations.
///
/// # Errors
/// Returns an error if neither dispatcher recognizes the name or the selected operation fails.
fn delegated(context: &Context, root: &Path, arguments: &Value) -> Result<Value, String> {
    crate::plugins::job(&context.wire_name, root, arguments)
        .unwrap_or_else(|| crate::files::execute(context, root, &context.wire_name, arguments))
}

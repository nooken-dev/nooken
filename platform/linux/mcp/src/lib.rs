//! Local stdio Model Context Protocol server for the Puffin Bay Linux player.
//!
//! The server advertises the game's tools while offline. Live operations use an
//! inbox discovered under the same user's private runtime directory.

#![deny(missing_docs)]

mod authoring;
mod catalog;
mod meetings;
mod protocol;
mod session;

use std::env;
use std::ffi::OsString;
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use serde_json::{Map, Value, json};

use crate::protocol::Server;
use crate::session::{Island, Reply, error_reply, no_session_reply};

/// Run the stdio server or one of the installed command's one-shot actions.
///
/// `arguments` starts after the executable name. Only JSON is written to `output`.
/// `diagnostics` receives command usage for invalid options. A one-shot action
/// returns a failing exit status when its JSON reply contains a game error.
///
/// # Errors
/// Returns an I/O error if the process cannot read its input or release metadata,
/// or cannot write its JSON response or usage.
///
/// # Examples
///
/// ```
/// use puffin_bay_mcp::run;
/// use std::process::ExitCode;
///
/// let request = b"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}\n";
/// let mut output = Vec::new();
/// let status = run([], request.as_slice(), &mut output, Vec::new()).unwrap();
/// assert_eq!(status, ExitCode::SUCCESS);
/// assert_eq!(output, b"{\"id\":1,\"jsonrpc\":\"2.0\",\"result\":{}}\n");
/// ```
///
/// Session discovery is internal so callers cannot nominate an arbitrary inbox.
///
/// ```compile_fail,E0603
/// use puffin_bay_mcp::session::Island;
/// ```
pub fn run(
    arguments: impl IntoIterator<Item = OsString>,
    input: impl BufRead,
    mut output: impl Write,
    mut diagnostics: impl Write,
) -> io::Result<ExitCode> {
    let arguments: Vec<_> = arguments.into_iter().collect();
    match Command::parse(&arguments) {
        Some(Command::Stdio) => {
            let resources = env::var_os("PUFFIN_MCP_RESOURCES").map_or_else(|| PathBuf::from(env!("CARGO_MANIFEST_DIR")), PathBuf::from);
            Server::new(resources, env::var("PUFFIN_CLIENT_TOKEN").ok())?.serve(input, output)?;
            Ok(ExitCode::SUCCESS)
        }
        Some(Command::OneShot(action)) => {
            let reply = action.execute();
            let status = if reply.contains_key("error") {
                ExitCode::FAILURE
            } else {
                ExitCode::SUCCESS
            };
            writeln!(output, "{}", Value::Object(reply))?;
            output.flush()?;
            Ok(status)
        }
        None => {
            writeln!(
                diagnostics,
                "Use --install-plugin FILE.zip, --tutorial-connect CODE, or --tutorial-build preview|place."
            )?;
            Ok(ExitCode::from(2))
        }
    }
}

/// The modes exposed by the managed launcher and the tutorial.
enum Command<'arguments> {
    /// Serve newline-delimited requests and responses.
    Stdio,
    /// Send a single tool request and exit.
    OneShot(Action<'arguments>),
}

/// Supported noninteractive commands that return a single game reply.
enum Action<'arguments> {
    /// Inspect and install a local ZIP for player review.
    InstallPlugin(&'arguments Path),
    /// Report the connection code for the current onboarding lesson.
    Connect(&'arguments str),
    /// Preview or place the tutorial's starter village.
    Build(BuildAction),
}

/// The two modes of the starter village command.
enum BuildAction {
    /// Calculate the placement without editing the island.
    Preview,
    /// Save the proposed village on the island.
    Place,
}

impl<'arguments> Command<'arguments> {
    /// Parse the external command arguments, preserving native filenames for ZIP paths.
    fn parse(arguments: &'arguments [OsString]) -> Option<Self> {
        match arguments {
            [] => Some(Self::Stdio),
            [option, path] if option == "--install-plugin" => Some(Self::OneShot(Action::InstallPlugin(Path::new(path)))),
            [option, code] if option == "--tutorial-connect" => Some(Self::OneShot(Action::Connect(code.to_str()?))),
            [option, action] if option == "--tutorial-build" => match action.to_str()? {
                "preview" => Some(Self::OneShot(Action::Build(BuildAction::Preview))),
                "place" => Some(Self::OneShot(Action::Build(BuildAction::Place))),
                _ => None,
            },
            _ => None,
        }
    }
}

impl Action<'_> {
    /// Run a one-shot action and translate communication failures into CLI replies.
    fn execute(self) -> Reply {
        let island = Island::discover();
        let (name, arguments) = match self {
            Self::InstallPlugin(path) => {
                return authoring::install_plugin(island.as_ref(), path)
                    .unwrap_or_else(|_| error_reply("Couldn’t stage the plugin ZIP or communicate with the island."));
            }
            Self::Connect(code) => ("puffin_confirm_tutorial_agent", Map::from_iter([("code".into(), json!(code))])),
            Self::Build(action) => (
                "puffin_build_starter_village",
                Map::from_iter([("preview".into(), json!(matches!(action, BuildAction::Preview)))]),
            ),
        };
        island.map_or_else(no_session_reply, |island| {
            island
                .submit(name, &arguments)
                .unwrap_or_else(|_| error_reply("Couldn’t reach the island. Return to the lesson and try again."))
        })
    }
}

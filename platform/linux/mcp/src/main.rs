//! Linux executable for the managed Puffin Bay MCP command.

use std::env;
use std::io;
use std::process::ExitCode;

/// Route process arguments and standard streams to the MCP application.
///
/// # Errors
/// Returns stream or release metadata I/O errors on process startup or shutdown.
fn main() -> io::Result<ExitCode> {
    puffin_bay_mcp::run(env::args_os().skip(1), io::stdin().lock(), io::stdout().lock(), io::stderr().lock())
}

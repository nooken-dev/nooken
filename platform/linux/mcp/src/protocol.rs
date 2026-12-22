//! MCP discovery, the legacy handshake, and validated JSON-RPC dispatch.

use std::fs;
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};

use serde_json::{Map, Value, json};

use crate::catalog::Catalog;
use crate::session::{CommunicationError, Island, Reply, error_reply, no_session_reply};
use crate::{authoring, meetings};

/// The discovery protocol, which adds completion and cache metadata.
const DISCOVERY_VERSION: &str = "2026-07-28";
/// Versions negotiated through the initialization handshake, newest first.
const LEGACY_VERSIONS: [&str; 4] = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"];
/// Metadata key for a client's protocol selection on an individual request.
const PROTOCOL_VERSION_KEY: &str = "io.modelcontextprotocol/protocolVersion";
/// Instructions for supported object removal and undo.
const REMOVAL_INSTRUCTIONS: &str = "For object removal use puffin_despawn with an ID from puffin_objects. \
    To clear an island or room, use puffin_clear_area with the current area ID \
    from puffin_area. Preview first, check the scope and report skipped pieces. \
    One puffin_history undo restores a batch.";

/// An MCP server with one inherited client identity and a fixed release's tool definitions.
pub(crate) struct Server {
    /// Tool definitions used for both discovery and argument validation.
    catalog: Catalog,
    /// Source directory containing the version-matched authoring guides.
    resources: PathBuf,
    /// Release string advertised in discovery and the legacy handshake.
    version: String,
    /// Optional identity inherited from the client window that opened the server.
    client_token: Option<String>,
}

impl Server {
    /// Load release metadata and build the offline catalog.
    ///
    /// # Errors
    /// Returns I/O or decoding errors if an installed revision file cannot be read.
    pub(crate) fn new(resources: PathBuf, client_token: Option<String>) -> io::Result<Self> {
        Ok(Self {
            catalog: Catalog::new(),
            version: release_version(&resources)?,
            resources,
            client_token: client_token.filter(|token| !token.is_empty()),
        })
    }

    /// Read one JSON-RPC message per line and flush each reply immediately.
    ///
    /// # Errors
    /// Returns errors reading or writing the stdio transport.
    pub(crate) fn serve(&self, mut input: impl BufRead, mut output: impl Write) -> io::Result<()> {
        let mut line = Vec::new();
        while input.read_until(b'\n', &mut line)? != 0 {
            let reply = match serde_json::from_slice(&line) {
                Ok(request) => self.reply(&request),
                Err(_) => Some(rpc_reply(&Value::Null, Err(RpcError::InvalidJson))),
            };
            if let Some(reply) = reply {
                writeln!(output, "{reply}")?;
                output.flush()?;
            }
            line.clear();
        }
        Ok(())
    }

    /// Check the JSON-RPC envelope and suppress replies to valid notifications.
    fn reply(&self, request: &Value) -> Option<Value> {
        let Some(method) = request
            .get("method")
            .and_then(Value::as_str)
            .filter(|_| request["jsonrpc"] == "2.0")
        else {
            return Some(rpc_reply(&request["id"], Err(RpcError::InvalidRequest)));
        };
        let identifier = request.get("id")?;
        Some(rpc_reply(identifier, self.dispatch(method, request.get("params"))))
    }

    /// Route requests after checking the params object and any protocol version.
    ///
    /// # Errors
    /// Reports malformed parameters, unsupported versions, or unknown MCP methods.
    fn dispatch(&self, method: &str, parameters: Option<&Value>) -> Result<Value, RpcError> {
        let defaults = Map::new();
        let parameters = parameters.map_or(Ok(&defaults), |value| value.as_object().ok_or(RpcError::InvalidParams))?;
        let protocol = Protocol::from_parameters(parameters)?;
        let method = Method::parse(method).ok_or(RpcError::UnknownMethod)?;
        let mut result = match method {
            Method::Initialize => self.initialize(parameters),
            Method::Discover => json!({
                "resultType": "complete", "supportedVersions": supported_versions(),
                "_meta": {"io.modelcontextprotocol/serverInfo": self.server_info()}, "capabilities": capabilities()
            }),
            Method::Ping => json!({}),
            Method::ToolsList => json!({"tools": self.catalog.list(meetings_enabled(Island::discover().as_ref()))}),
            Method::PromptsList => {
                let prompts: Vec<_> = meetings_enabled(Island::discover().as_ref())
                    .then(meetings::prompt_definition)
                    .into_iter()
                    .collect();
                json!({"prompts": prompts})
            }
            Method::PromptsGet => {
                let prompt = meetings_enabled(Island::discover().as_ref())
                    .then(|| meetings::prompt(parameters.get("name"), parameters.get("arguments")))
                    .flatten();
                prompt.ok_or(RpcError::UnknownPrompt)?
            }
            Method::ToolsCall => self.call_tool(parameters)?,
        };
        if protocol == Protocol::Discovery {
            result["resultType"] = json!("complete");
        }
        if let Some(ttl) = method.private_cache_ttl(protocol) {
            result["ttlMs"] = json!(ttl);
            result["cacheScope"] = json!("private");
        }
        Ok(result)
    }

    /// Advertise the tools facade and negotiate an earlier MCP protocol version.
    fn initialize(&self, parameters: &Map<String, Value>) -> Value {
        let preferred = parameters
            .get("protocolVersion")
            .and_then(Value::as_str)
            .filter(|version| LEGACY_VERSIONS.contains(version))
            .unwrap_or(LEGACY_VERSIONS[0]);
        let instructions = [
            Some(authoring::INSTRUCTIONS),
            meetings_enabled(Island::discover().as_ref()).then_some(meetings::INSTRUCTIONS),
            Some(REMOVAL_INSTRUCTIONS),
        ];
        json!({
            "protocolVersion": preferred, "serverInfo": self.server_info(), "capabilities": capabilities(),
            "instructions": instructions.into_iter().flatten().collect::<Vec<_>>().join(" ")
        })
    }

    /// Build the server identity shared by both MCP handshakes.
    fn server_info(&self) -> Value {
        json!({"name": "puffin-bay", "version": self.version})
    }

    /// Validate a tool call and attach its regular result plus any image content.
    ///
    /// # Errors
    /// Unknown tools use the JSON-RPC error channel. Known tools return game errors
    /// as MCP content so callers can read a localized diagnostic from the island.
    fn call_tool(&self, parameters: &Map<String, Value>) -> Result<Value, RpcError> {
        let tool = parameters
            .get("name")
            .and_then(Value::as_str)
            .and_then(|name| self.catalog.find(name))
            .ok_or(RpcError::UnknownTool)?;
        let defaults = Map::new();
        let arguments = parameters.get("arguments").map_or(Some(&defaults), Value::as_object);
        let island = Island::discover();
        let meetings_enabled = (tool.is_meetings() || tool.name() == "puffin_open_panel") && meetings_enabled(island.as_ref());
        let (payload, extra) = if tool.is_meetings() && !meetings_enabled {
            (
                error_reply(&format!(
                    "Enable {} in Settings → Integrations → Plugins in the running island.",
                    meetings::NAME
                )),
                Vec::new(),
            )
        } else if let Some(arguments) = arguments.filter(|arguments| tool.accepts(arguments, meetings_enabled)) {
            self.execute_tool(tool.name(), tool.is_meetings(), island.as_ref(), arguments.clone())
                .unwrap_or_else(|_| {
                    (
                        error_reply("Island communication failed. Inspect the scene before retrying."),
                        Vec::new(),
                    )
                })
        } else {
            (error_reply("Invalid arguments."), Vec::new())
        };
        let is_error = payload.contains_key("error");
        let text = json!({"type": "text", "text": Value::Object(payload).to_string()});
        let content: Vec<_> = std::iter::once(text).chain(extra).collect();
        Ok(json!({"isError": is_error, "content": content}))
    }

    /// Execute a validated tool, pinning the session over any follow-up calls.
    ///
    /// # Errors
    /// Returns communication errors encountered during the exchange with the game.
    fn execute_tool(
        &self,
        name: &str,
        meeting_tool: bool,
        island: Option<&Island>,
        mut arguments: Map<String, Value>,
    ) -> Result<(Reply, Vec<Value>), CommunicationError> {
        if name == "puffin_import_collection" {
            return authoring::import_collection(island, arguments).map(|reply| (reply, Vec::new()));
        }
        let Some(island) = island else {
            return Ok((no_session_reply(), Vec::new()));
        };
        if meeting_tool {
            return meetings::call(island, name, arguments, |island, activity| self.report_activity(island, activity));
        }

        let behavior = ForwardedTool::from_name(name);
        if behavior == ForwardedTool::WindowIdentity {
            self.attach_client(&mut arguments);
        }
        let mut response = island.submit(name, &arguments)?;
        match behavior {
            ForwardedTool::AuthoringInfo if !response.contains_key("error") => {
                response.insert("guide".into(), serde_json::to_value(self.resources.join("README.md"))?);
                response.insert(
                    "playable_character_guide".into(),
                    serde_json::to_value(self.resources.join("skills/puffin-bay/references/playable-character-clips.md"))?,
                );
            }
            ForwardedTool::OpenApp if arguments.get("new_window").and_then(Value::as_bool) == Some(true) => {
                if let (Some("chrome" | "firefox"), Some(browser)) = (
                    response.get("app").and_then(Value::as_str),
                    response
                        .get("id")
                        .and_then(Value::as_str)
                        .filter(|identifier| !identifier.is_empty()),
                ) {
                    self.report_activity(
                        island,
                        Map::from_iter([("status".into(), json!("web")), ("browser".into(), json!(browser))]),
                    );
                }
            }
            _ => {}
        }
        Ok((response, Vec::new()))
    }

    /// Forward an internal activity report as a best-effort animation hint.
    fn report_activity(&self, island: &Island, mut activity: Map<String, Value>) {
        if self.client_token.is_some() {
            self.attach_client(&mut activity);
            // An animation can expire after the original tool has already succeeded.
            let _ = island.submit("puffin_activity", &activity);
        }
    }

    /// Add the inherited window identity after public arguments have passed validation.
    fn attach_client(&self, arguments: &mut Map<String, Value>) {
        if let Some(token) = &self.client_token {
            arguments.insert("_client".into(), json!(token));
        }
    }
}

/// Special handling for base tools that otherwise forward directly to Godot.
#[derive(PartialEq, Eq)]
enum ForwardedTool {
    /// Plain forwarding with no adapter-specific processing.
    Control,
    /// Annotate a request with an inherited client identifier.
    WindowIdentity,
    /// Append the adapter's local guide paths to the result.
    AuthoringInfo,
    /// Report a newly opened browser for a managed client.
    OpenApp,
}

impl ForwardedTool {
    /// Select handling for a tool already known to the base catalog.
    fn from_name(name: &str) -> Self {
        match name {
            "puffin_activity" | "puffin_notify" | "puffin_confirm" => Self::WindowIdentity,
            "puffin_authoring" => Self::AuthoringInfo,
            "puffin_open_app" => Self::OpenApp,
            _ => Self::Control,
        }
    }
}

/// The two response envelopes supported by the same server.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Protocol {
    /// JSON-RPC initialization and legacy tool calls.
    Legacy,
    /// Versioned request metadata and discovery-style results.
    Discovery,
}

impl Protocol {
    /// Check the optional metadata and select the response envelope.
    ///
    /// # Errors
    /// Reject a malformed metadata object or a version outside the advertised list.
    fn from_parameters(parameters: &Map<String, Value>) -> Result<Self, RpcError> {
        let Some(metadata) = parameters.get("_meta") else {
            return Ok(Self::Legacy);
        };
        let metadata = metadata.as_object().ok_or(RpcError::InvalidParams)?;
        let Some(version) = metadata.get(PROTOCOL_VERSION_KEY).filter(|version| !version.is_null()) else {
            return Ok(Self::Legacy);
        };
        match version.as_str() {
            Some(DISCOVERY_VERSION) => Ok(Self::Discovery),
            Some(version) if LEGACY_VERSIONS.contains(&version) => Ok(Self::Legacy),
            _ => Err(RpcError::UnsupportedVersion(version.clone())),
        }
    }
}

/// Requests implemented by the server, excluding notifications.
#[derive(Clone, Copy)]
enum Method {
    /// Legacy lifecycle handshake.
    Initialize,
    /// Discover version support and capabilities.
    Discover,
    /// Confirm that the server can respond.
    Ping,
    /// Enumerate currently available tools.
    ToolsList,
    /// Call a tool with arguments.
    ToolsCall,
    /// Enumerate currently available prompts.
    PromptsList,
    /// Render one prompt with its arguments.
    PromptsGet,
}

impl Method {
    /// Parse the JSON-RPC method string at the wire boundary.
    fn parse(method: &str) -> Option<Self> {
        match method {
            "initialize" => Some(Self::Initialize),
            "server/discover" => Some(Self::Discover),
            "ping" => Some(Self::Ping),
            "tools/list" => Some(Self::ToolsList),
            "tools/call" => Some(Self::ToolsCall),
            "prompts/list" => Some(Self::PromptsList),
            "prompts/get" => Some(Self::PromptsGet),
            _ => None,
        }
    }

    /// Return cache guidance in milliseconds for discovery clients.
    fn private_cache_ttl(self, protocol: Protocol) -> Option<u32> {
        match self {
            Self::Discover => Some(60_000),
            Self::ToolsList if protocol == Protocol::Discovery => Some(1000),
            _ => None,
        }
    }
}

/// External request failures that require a JSON-RPC error response.
enum RpcError {
    /// Input was not valid UTF-8 JSON.
    InvalidJson,
    /// A valid JSON value lacked the JSON-RPC request envelope.
    InvalidRequest,
    /// The params or metadata field was not an object.
    InvalidParams,
    /// The method is outside this server's supported surface.
    UnknownMethod,
    /// The tool name was absent from the catalog.
    UnknownTool,
    /// The prompt was unavailable or its arguments were invalid.
    UnknownPrompt,
    /// The client requested a protocol version outside the supported list.
    UnsupportedVersion(Value),
}

impl RpcError {
    /// Encode the error with its existing client-facing code and message.
    fn into_wire(self) -> Value {
        let (code, message) = match self {
            Self::InvalidJson => (-32700, "Invalid JSON"),
            Self::InvalidRequest => (-32600, "Invalid request"),
            Self::InvalidParams => (-32602, "Invalid params"),
            Self::UnknownMethod => (-32601, "Unknown method"),
            Self::UnknownTool => (-32602, "Unknown tool"),
            Self::UnknownPrompt => (-32602, "Choose an available prompt and supply its arguments."),
            Self::UnsupportedVersion(requested) => {
                return json!({"code": -32022, "message": "Unsupported protocol version",
                    "data": {"supported": supported_versions(), "requested": requested}});
            }
        };
        json!({"code": code, "message": message})
    }
}

/// Compose a JSON-RPC reply using the caller's request identifier.
fn rpc_reply(identifier: &Value, result: Result<Value, RpcError>) -> Value {
    match result {
        Ok(result) => json!({"jsonrpc": "2.0", "id": identifier, "result": result}),
        Err(error) => json!({"jsonrpc": "2.0", "id": identifier, "error": error.into_wire()}),
    }
}

/// Enumerate capabilities common to the discovery and legacy protocols.
fn capabilities() -> Value {
    json!({"tools": {}, "prompts": {}})
}

/// Return supported protocol versions in discovery preference order.
fn supported_versions() -> Vec<&'static str> {
    std::iter::once(DISCOVERY_VERSION).chain(LEGACY_VERSIONS).collect()
}

/// Check whether the game currently exposes the bundled Meetings plugin.
fn meetings_enabled(island: Option<&Island>) -> bool {
    island.is_some_and(|island| island.plugin_enabled(meetings::ID))
}

/// Read the revision from an installed release, or use the crate version in a checkout.
///
/// # Errors
/// Returns other filesystem or decoding errors reading the installed revision.
fn release_version(resources: &Path) -> io::Result<String> {
    if let Some(root) = resources.ancestors().nth(3) {
        match fs::read_to_string(root.join(".revision")) {
            Ok(revision) => return Ok(revision.trim().chars().take(7).chain("/dev".chars()).collect()),
            Err(error) if error.kind() == io::ErrorKind::NotFound => {}
            Err(error) => return Err(error),
        }
    }
    Ok(env!("CARGO_PKG_VERSION").into())
}

#[cfg(test)]
mod tests {
    //! Wire regressions independent of any game profile.

    use super::*;

    /// Replay the raw frames and return each JSON response from stdout.
    fn responses(input: &str) -> Vec<Value> {
        let directory = tempfile::tempdir().unwrap();
        let server = Server::new(directory.path().to_owned(), None).unwrap();
        let mut output = Vec::new();
        server.serve(input.as_bytes(), &mut output).unwrap();
        String::from_utf8(output)
            .unwrap()
            .lines()
            .map(|line| serde_json::from_str(line).unwrap())
            .collect()
    }

    /// Invalid JSON produces an error and subsequent valid frames still reach the server.
    #[test]
    fn malformed_frame_does_not_consume_the_next_request() {
        let responses = responses(concat!(
            "{\"invalid\":NaN}\n",
            "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n",
            "{\"jsonrpc\":\"2.0\",\"id\":\"client-ping\",\"method\":\"ping\"}\n"
        ));
        assert_eq!(
            responses,
            [
                json!({"jsonrpc": "2.0", "id": null, "error": {"code": -32700, "message": "Invalid JSON"}}),
                json!({"jsonrpc": "2.0", "id": "client-ping", "result": {}}),
            ]
        );
    }

    /// The discovery handshake includes the supported versions and private cache guidance.
    #[test]
    fn discover_reports_completion_and_versions() {
        let responses = responses(r#"{"jsonrpc":"2.0","id":2,"method":"server/discover"}"#);
        let result = &responses[0]["result"];
        assert_eq!(result["resultType"], "complete");
        assert_eq!(result["supportedVersions"], json!(supported_versions()));
        assert_eq!(result["cacheScope"], "private");
        assert_eq!(result["ttlMs"], 60_000);
    }

    /// Clients can recover from a version mismatch using the advertised alternatives.
    #[test]
    fn unknown_protocol_version_includes_supported_versions() {
        let responses = responses(
            r#"{"jsonrpc":"2.0","id":3,"method":"ping","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"1900-01-01"}}}"#,
        );
        assert_eq!(responses[0]["error"]["code"], -32022);
        assert_eq!(responses[0]["error"]["data"]["supported"], json!(supported_versions()));
        assert_eq!(responses[0]["error"]["data"]["requested"], "1900-01-01");
    }
}

//! Published MCP tools and the argument checks that protect the island inbox.

use serde_json::{Map, Value, json};

mod authoring;
mod game;
mod island;
mod meetings;
mod schema;
mod workspace;
mod world;

use schema::{Field, Object, Schema};

/// Prepends the standard page arguments to an island, desktop or meeting listing.
fn paginated(fields: impl IntoIterator<Item = Field>) -> Vec<Field> {
    [
        Field::optional("offset", Schema::integer(0, 1_000_000)),
        Field::optional("limit", Schema::integer(1, 50)),
    ]
    .into_iter()
    .chain(fields)
    .collect()
}

/// The stable discovery sequence, including the tools supplied by the bundled Meetings plugin.
pub(crate) struct Catalog {
    /// Tool definitions in publication order.
    tools: Vec<Tool>,
}

impl Catalog {
    /// Builds the supported tool table once for this MCP process.
    pub(crate) fn new() -> Self {
        let mut tools = island::tools();
        tools.extend(authoring::tools());
        tools.extend(game::tools());
        tools.extend(world::tools());
        tools.extend(workspace::tools());
        tools.extend(meetings::tools().into_iter().map(Tool::for_meetings));
        Self { tools }
    }

    /// Looks up a tool even if its owning plugin is currently disabled, so callers can explain how to enable it.
    pub(crate) fn find(&self, name: &str) -> Option<&Tool> {
        self.tools.iter().find(|tool| tool.name() == name)
    }

    /// Publishes only active tools, with the Meetings panel included when the plugin is enabled.
    pub(crate) fn list(&self, meetings_enabled: bool) -> Vec<Value> {
        self.tools
            .iter()
            .filter(|tool| !tool.is_meetings() || meetings_enabled)
            .map(|tool| tool.discovery_entry(meetings_enabled))
            .collect()
    }
}

/// MCP hints for the effects of a tool call.
#[derive(Clone, Copy)]
enum Effect {
    /// Reads island state without a persistent change.
    ReadOnly,
    /// Changes island state without removing data.
    IslandEdit,
    /// Can remove or replace island data.
    DestructiveIslandEdit,
    /// Can activate software or a resource outside the game.
    ExternalAction,
    /// Can replace data or close software outside the game.
    DestructiveExternalAction,
}

impl Effect {
    /// Encodes the MCP effect hints for discovery.
    fn annotations(self) -> Value {
        let read_only = matches!(self, Self::ReadOnly);
        json!({
            "readOnlyHint": read_only,
            "destructiveHint": matches!(self, Self::DestructiveIslandEdit | Self::DestructiveExternalAction),
            "idempotentHint": read_only,
            "openWorldHint": matches!(self, Self::ExternalAction | Self::DestructiveExternalAction),
        })
    }
}

/// The source that owns a tool's availability.
#[derive(Clone, Copy)]
enum Owner {
    /// Part of the core island API.
    Island,
    /// Part of the bundled Meetings plugin.
    Meetings,
}

/// A callable MCP tool and the schema used for both publication and validation.
pub(crate) struct Tool {
    /// Stable MCP wire name, also used in the Godot inbox.
    name: &'static str,
    /// The tool's documentation for agents.
    description: &'static str,
    /// A closed object of named arguments.
    arguments: Object,
    /// The call's side-effect annotations.
    effect: Effect,
    /// Chooses when to expose the tool to clients.
    owner: Owner,
}

impl Tool {
    /// Declares a core tool with the given wire name, argument fields and effect annotation.
    fn new(name: &'static str, description: &'static str, fields: Vec<Field>, effect: Effect) -> Self {
        Self {
            name,
            description,
            arguments: Object::new(fields),
            effect,
            owner: Owner::Island,
        }
    }

    /// Assigns this definition to the bundled Meetings plugin.
    fn for_meetings(mut self) -> Self {
        self.owner = Owner::Meetings;
        self
    }

    /// Returns the stable name sent to the island.
    pub(crate) fn name(&self) -> &'static str {
        self.name
    }

    /// Returns whether this definition requires the Meetings plugin.
    pub(crate) fn is_meetings(&self) -> bool {
        matches!(self.owner, Owner::Meetings)
    }

    /// Checks required arguments, types, bounds and availability-dependent choices before dispatch.
    pub(crate) fn accepts(&self, arguments: &Map<String, Value>, meetings_enabled: bool) -> bool {
        self.arguments.accepts(arguments, meetings_enabled)
    }

    /// Builds the discovery object using the same argument rules as dispatch.
    fn discovery_entry(&self, meetings_enabled: bool) -> Value {
        json!({
            "name": self.name,
            "description": self.description,
            "inputSchema": self.arguments.discovery_schema(meetings_enabled),
            "annotations": self.effect.annotations(),
        })
    }
}

#[cfg(test)]
mod tests {
    //! Catalog-level regression tests for tool ownership and shared validation.

    use super::Catalog;
    use serde_json::json;
    use std::collections::HashSet;

    /// Discovery lists each wire name once.
    #[test]
    fn tool_names_are_unique() {
        let catalog = Catalog::new();
        let tools = catalog.list(true);
        let names: HashSet<_> = tools.iter().map(|tool| tool["name"].as_str().unwrap()).collect();
        assert_eq!(tools.len(), names.len());
    }

    /// The bundled meeting tools are visible only with the plugin enabled.
    #[test]
    fn lists_meeting_tools_only_when_enabled() {
        let catalog = Catalog::new();
        assert!(catalog.find("puffin_upload_artwork").unwrap().is_meetings());
        assert!(!catalog.list(false).iter().any(|tool| tool["name"] == "puffin_upload_artwork"));
        assert!(catalog.list(true).iter().any(|tool| tool["name"] == "puffin_upload_artwork"));
    }

    /// The meeting panel appears in discovery exactly when callers can open it.
    #[test]
    fn discovery_and_validation_agree_on_meetings_panel() {
        let catalog = Catalog::new();
        let arguments = json!({"panel": "meetings"});
        let panel_tool = catalog.find("puffin_open_panel").unwrap();
        for enabled in [false, true] {
            let tools = catalog.list(enabled);
            let panel_schema = &tools.iter().find(|tool| tool["name"] == panel_tool.name()).unwrap()["inputSchema"];
            let panels = panel_schema["properties"]["panel"]["enum"].as_array().unwrap();
            assert_eq!(panels.contains(&json!("meetings")), enabled);
            assert_eq!(panel_tool.accepts(arguments.as_object().unwrap(), enabled), enabled);
        }
    }
}

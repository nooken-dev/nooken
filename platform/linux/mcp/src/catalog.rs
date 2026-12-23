//! Published MCP tools and the argument checks that protect the island inbox.

use serde_json::{Map, Value, json};

mod authoring;
mod game;
mod island;
mod schema;
mod workspace;
mod world;

use schema::{Field, Object, Schema};

/// Prepends the standard page arguments to an island or desktop listing.
fn paginated(fields: impl IntoIterator<Item = Field>) -> Vec<Field> {
    [
        Field::optional("offset", Schema::integer(0, 1_000_000)),
        Field::optional("limit", Schema::integer(1, 50)),
    ]
    .into_iter()
    .chain(fields)
    .collect()
}

/// The stable discovery sequence.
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
        Self { tools }
    }

    /// Looks up a tool by its wire name.
    pub(crate) fn find(&self, name: &str) -> Option<&Tool> {
        self.tools.iter().find(|tool| tool.name() == name)
    }

    /// Publishes the supported tools.
    pub(crate) fn list(&self) -> Vec<Value> {
        self.tools.iter().map(Tool::discovery_entry).collect()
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
}

impl Tool {
    /// Declares a core tool with the given wire name, argument fields and effect annotation.
    fn new(name: &'static str, description: &'static str, fields: Vec<Field>, effect: Effect) -> Self {
        Self {
            name,
            description,
            arguments: Object::new(fields),
            effect,
        }
    }

    /// Returns the stable name sent to the island.
    pub(crate) fn name(&self) -> &'static str {
        self.name
    }

    /// Checks required arguments, types, bounds and availability-dependent choices before dispatch.
    pub(crate) fn accepts(&self, arguments: &Map<String, Value>) -> bool {
        self.arguments.accepts(arguments)
    }

    /// Builds the discovery object using the same argument rules as dispatch.
    fn discovery_entry(&self) -> Value {
        json!({
            "name": self.name,
            "description": self.description,
            "inputSchema": self.arguments.discovery_schema(),
            "annotations": self.effect.annotations(),
        })
    }
}

#[cfg(test)]
mod tests {
    //! Catalog-level regression tests for tool discovery and validation.

    use super::Catalog;
    use serde_json::json;
    use std::collections::HashSet;

    /// Discovery lists each wire name once.
    #[test]
    fn tool_names_are_unique() {
        let catalog = Catalog::new();
        let tools = catalog.list();
        let names: HashSet<_> = tools.iter().map(|tool| tool["name"].as_str().unwrap()).collect();
        assert_eq!(tools.len(), names.len());
    }

    #[test]
    fn retired_features_are_not_discoverable() {
        let catalog = Catalog::new();
        for name in ["puffin_upload_artwork", "puffin_radio", "puffin_app_set"] {
            assert!(catalog.find(name).is_none());
        }
        let open = catalog.find("puffin_open_panel").unwrap();
        for panel in ["phone", "projects", "meetings", "album", "tuner", "camera"] {
            assert!(!open.accepts(json!({"panel": panel}).as_object().unwrap()));
        }
        assert!(open.accepts(json!({"panel": "bag"}).as_object().unwrap()));
    }
}

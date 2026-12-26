//! A single Sway output and window-tree sample in logical desktop coordinates.

use std::io;
use std::path::Path;

use nooken_outputs::{Request, connector, exchange};
use serde::{Deserialize, Serialize};

/// The installed dedicated desktop rules and companion windows share this prefix.
const DOCK_TITLE: &str = "Nooken workspace · ";

/// Absolute position and dimensions reported by Sway, including negative monitor origins.
#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq, Serialize)]
pub(crate) struct Rect {
    /// Left edge.
    #[serde(rename = "x")]
    left: i32,
    /// Top edge.
    #[serde(rename = "y")]
    top: i32,
    /// Number of horizontal logical pixels.
    width: i32,
    /// Number of vertical logical pixels.
    height: i32,
}

impl Rect {
    /// Double both centers to preserve half-pixel distances when comparing odd monitor sizes.
    pub(crate) fn doubled_center(self) -> [i64; 2] {
        [
            2 * i64::from(self.left) + i64::from(self.width),
            2 * i64::from(self.top) + i64::from(self.height),
        ]
    }
}

/// Only the current mode's refresh rate is needed for camera pacing.
#[derive(Deserialize)]
struct Mode {
    /// Millihertz, with zero indicating an unknown display rate.
    #[serde(default)]
    refresh: i32,
}

/// The compositor can report inactive outputs with no valid mode or geometry.
#[derive(Deserialize)]
struct Report {
    /// Raw, untrusted output identifier.
    name: String,
    /// Whether the connector is enabled.
    active: bool,
    /// Current protocol's power flag.
    power: Option<bool>,
    /// Older Sway equivalent of the power flag.
    dpms: Option<bool>,
    /// Desktop rectangle, absent on some disconnected connectors.
    rect: Option<Rect>,
    /// Fractional scale used by the desktop.
    scale: Option<f64>,
    /// Whether this is the keyboard seat's focused output.
    #[serde(default)]
    focused: bool,
    /// Visible workspace, if one has been assigned.
    current_workspace: Option<String>,
    /// Current video mode.
    current_mode: Option<Mode>,
}

/// A live monitor. Only validated names can enter Sway commands.
pub(crate) struct Output {
    /// Validated physical or headless connector.
    name: String,
    /// Active desktop rectangle.
    pub(crate) rect: Rect,
    /// Millihertz supplied to the game.
    pub(crate) refresh: i32,
    /// Fractional scale supplied to companion workspaces.
    pub(crate) scale: f64,
    /// Shortcut destination when no explicit connector was supplied.
    pub(crate) focused: bool,
    /// Currently exposed workspace.
    pub(crate) workspace: Option<String>,
}

impl Output {
    /// Exclude sleeping, disconnected, internal and malformed connectors.
    fn active(report: Report) -> Option<Self> {
        if !report.active || !report.power.or(report.dpms).unwrap_or(true) || !connector(&report.name) {
            return None;
        }
        Some(Self {
            name: report.name,
            rect: report.rect?,
            refresh: report.current_mode.map_or(0, |mode| mode.refresh),
            scale: report.scale.unwrap_or(1.0),
            focused: report.focused,
            workspace: report.current_workspace,
        })
    }

    /// Get the literal output name after validation.
    pub(crate) fn name(&self) -> &str {
        &self.name
    }

    /// Route companion surfaces to the right display before their first Vulkan submission.
    /// A decimal point in the connector is a literal character in the Sway title regex.
    pub(crate) fn assignment(&self) -> String {
        let escaped = self.name.replace('.', r"\\.");
        format!(
            r#"for_window [app_id="GameOS" title="^{DOCK_TITLE}{escaped}( |$)"] move container to output {}"#,
            self.name
        )
    }
}

/// The only two tree boundaries that affect inherited placement.
#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Kind {
    /// A physical or internal output.
    Output,
    /// A workspace containing tiled and floating containers.
    Workspace,
    /// Roots, split nodes and individual surfaces.
    #[serde(other)]
    Container,
}

/// Older windows can use a class instead of a Wayland application identifier.
#[derive(Deserialize)]
struct Properties {
    /// Class supplied by the X11 client.
    class: Option<String>,
}

/// Read only the relevant fields of Sway's nested container tree.
#[derive(Deserialize)]
struct Node {
    /// Inherited placement is updated at output and workspace boundaries.
    #[serde(rename = "type")]
    kind: Kind,
    /// Container number used in commands.
    #[serde(rename = "id")]
    identifier: Option<u64>,
    /// An application window has a client process.
    pid: Option<i64>,
    /// Title or placement name.
    name: Option<String>,
    /// Native Wayland identifier.
    #[serde(rename = "app_id")]
    application_identifier: Option<String>,
    /// Fallback for applications with no Wayland identifier.
    window_properties: Option<Properties>,
    /// Only client windows need a rectangle.
    rect: Option<Rect>,
    /// Zero when a window does not cover its workspace.
    #[serde(default)]
    fullscreen_mode: i32,
    /// Tiled children precede floating children in traversal order.
    #[serde(default)]
    nodes: Vec<Self>,
    /// Detached floating containers can contain the main game.
    #[serde(default)]
    floating_nodes: Vec<Self>,
}

/// Distinguish the primary client from its companion surfaces and unrelated desktop apps.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Owner {
    /// The island window.
    Game,
    /// A secondary workspace belonging to the game process.
    Companion,
    /// A pre-existing client on the outer desktop.
    External,
}

/// A mapped application with output and workspace inherited from its ancestors.
pub(crate) struct Window<'tree> {
    /// Compositor-assigned container number.
    pub(crate) identifier: u64,
    /// Window classification, independent of the current keyboard focus.
    pub(crate) owner: Owner,
    /// Connector at the instant the tree was sampled.
    pub(crate) output: &'tree str,
    /// Workspace at the instant the tree was sampled.
    pub(crate) workspace: &'tree str,
    /// Absolute bounds of the client.
    pub(crate) rect: Rect,
    /// Whether this window can occlude the camera of a visible workspace.
    pub(crate) covers: bool,
}

impl Window<'_> {
    /// Refocus a game whose workspace is currently hidden.
    pub(crate) fn focus(&self) -> String {
        format!("[con_id={}] focus", self.identifier)
    }

    /// Keep an existing application alive without exposing it on the dedicated seat.
    pub(crate) fn park(&self) -> String {
        format!("[con_id={}] move scratchpad", self.identifier)
    }

    /// Refocus a rehomed workspace, moving it only if the old output is still attached to the client.
    pub(crate) fn move_to(&self, target: &Output) -> String {
        if self.output == target.name() {
            return self.focus();
        }
        format!("[con_id={}] move container to output {}, focus", self.identifier, target.name())
    }
}

impl Node {
    /// Extract a client only when its application and container can both be identified.
    fn window<'tree>(&'tree self, output: &'tree str, workspace: &'tree str) -> Option<Window<'tree>> {
        self.pid.filter(|number| *number != 0)?;
        let application = self
            .application_identifier
            .as_deref()
            .filter(|name| !name.is_empty())
            .or_else(|| self.window_properties.as_ref()?.class.as_deref().filter(|name| !name.is_empty()))?;
        let companion = self
            .name
            .as_deref()
            .is_some_and(|title| title.starts_with(DOCK_TITLE) || title.starts_with("Puffin Bay workspace · "));
        let owner = match (application, companion) {
            ("GameOS", true) => Owner::Companion,
            ("GameOS", false) => Owner::Game,
            _ => Owner::External,
        };
        Some(Window {
            identifier: self.identifier?,
            owner,
            output,
            workspace,
            rect: self.rect?,
            covers: self.fullscreen_mode != 0 && !companion,
        })
    }

    /// Preserve traversal order so the same primary game wins with tiled and floating windows.
    fn visit<'tree>(&'tree self, output: &'tree str, workspace: &'tree str, windows: &mut Vec<Window<'tree>>) {
        let (output, workspace) = match self.kind {
            Kind::Output => (self.name.as_deref().unwrap_or_default(), workspace),
            Kind::Workspace => (output, self.name.as_deref().unwrap_or_default()),
            Kind::Container => (output, workspace),
        };
        windows.extend(self.window(output, workspace));
        for child in self.nodes.iter().chain(&self.floating_nodes) {
            child.visit(output, workspace, windows);
        }
    }
}

/// Output order is significant for recovery when the game's display disappears.
pub(crate) struct Seat {
    /// Live outputs in compositor order.
    pub(crate) outputs: Vec<Output>,
    /// Tree retained while borrowed windows are in use.
    tree: Node,
}

impl Seat {
    /// Sample outputs and then the workspace tree using independent short-lived connections.
    ///
    /// # Errors
    /// Returns the transport or decode failure for either request.
    pub(crate) fn read(socket: &Path) -> io::Result<Self> {
        Ok(Self::from_reports(
            exchange(socket, Request::Outputs)?,
            exchange(socket, Request::Tree)?,
        ))
    }

    /// Preserve output order while removing disabled connectors from every downstream action.
    fn from_reports(reports: Vec<Report>, tree: Node) -> Self {
        Self {
            outputs: reports.into_iter().filter_map(Output::active).collect(),
            tree,
        }
    }

    /// Decode recorded output and tree replies through the same types used for live IPC.
    #[cfg(test)]
    pub(crate) fn sample(outputs: serde_json::Value, tree: serde_json::Value) -> Self {
        Self::from_reports(serde_json::from_value(outputs).unwrap(), serde_json::from_value(tree).unwrap())
    }

    /// Find a live output by its exact connector name.
    pub(crate) fn output(&self, name: &str) -> Option<&Output> {
        self.outputs.iter().find(|output| output.name == name)
    }

    /// Collect mapped windows once per sample, borrowing all names from the tree.
    pub(crate) fn windows(&self) -> Vec<Window<'_>> {
        let mut windows = Vec::new();
        self.tree.visit("", "", &mut windows);
        windows
    }
}

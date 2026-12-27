//! The minimal Nooked SDK guest from the plugin authoring guide.

use nooken_plugin_sdk::{
    Event, Input, NoContribution, Plugin, Reply, contribution_ids, export_plugin,
};

contribution_ids! {
    /// The commands declared in this package.
    enum Command {
        /// The Say hello action.
        Hello = "hello",
    }
}

/// A plugin that greets the player and sets a HUD line.
struct HelloIsland;

impl Plugin for HelloIsland {
    type Command = Command;
    type Viewer = NoContribution;

    fn on_event(input: Input<'_, Command, NoContribution>) -> Option<Reply> {
        match input.event {
            Event::Command(Command::Hello) => Some(
                Reply::new()
                    .notice("Hello from an add-on!")
                    .status("Hello Island is active"),
            ),
            _ => None,
        }
    }
}

export_plugin!(HelloIsland);

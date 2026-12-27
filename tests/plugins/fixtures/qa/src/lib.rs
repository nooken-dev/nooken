//! SDK guest exercised by the native plugin suite.

use nooken_plugin_sdk::{
    Event, Input, Plugin, Preview, Reply, SoundEffect, contribution_ids, export_plugin,
};

contribution_ids! {
    /// Commands declared by the game's QA package.
    enum Command {
        /// Say hello from the installed package.
        Hello = "hello",
    }
}

contribution_ids! {
    /// File viewers declared by the game's QA package.
    enum Viewer {
        /// Preview an imported test packet.
        Packet = "packet",
    }
}

/// Exercise SDK status, sound, and file preview replies inside the game.
struct QaPlugin;

impl Plugin for QaPlugin {
    type Command = Command;
    type Viewer = Viewer;

    fn on_event(input: Input<'_, Command, Viewer>) -> Option<Reply> {
        let reply = Reply::new()
            .status("QA plugin status")
            .sound(SoundEffect::StarChime);
        Some(match input.event {
            Event::LocalResponse { .. } => return None,
            Event::FileOpen(_) => reply.preview(Preview::Text {
                title: Some("Packet preview".to_owned()),
                text: "The plugin opened the file.".to_owned(),
            }),
            _ => reply,
        })
    }
}

export_plugin!(QaPlugin);

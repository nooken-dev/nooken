//! Responses accepted by the plugin host.

use crate::BuilderCollection;
use serde::Serialize;

/// A game sound the guest may request with the sound effects permission.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum SoundEffect {
    /// The short, built-in chime.
    StarChime,
}

/// A visitor's activity as presented by the island crew.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum VisitorState {
    /// Wait or wander.
    Ready,
    /// Show the thinking pose.
    Thinking,
    /// Use the crew's work pose and equipment.
    Working,
    /// Show the reply pose.
    Replying,
    /// Approach the player for attention.
    Attention,
}

/// A session visitor using the model and command declared in the manifest.
#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct Visitor {
    /// Stable ID within the plugin. Use an ASCII identifier of up to 40 characters.
    pub id: String,
    /// Activity to show on the island.
    pub state: VisitorState,
    /// Enter as a temporary helper.
    pub helper: bool,
}

/// The result of a file viewer action.
#[derive(Debug, Eq, PartialEq, Serialize)]
#[serde(untagged)]
pub enum Preview {
    /// A plain-text preview.
    Text {
        /// Optional heading above the content.
        #[serde(skip_serializing_if = "Option::is_none")]
        title: Option<String>,
        /// Preview content.
        text: String,
    },
    /// An error displayed in the viewer.
    Error {
        /// Player-facing error message.
        error: String,
    },
}

/// Effects that Nooked may apply after one event.
///
/// Effects can be combined. Nooked applies each permitted effect and uses the
/// preview on a file viewer request.
#[derive(Debug, Default, Serialize)]
pub struct Reply {
    /// Notification to display.
    #[serde(skip_serializing_if = "Option::is_none")]
    notice: Option<String>,
    /// HUD text, or an empty string to clear the existing text.
    #[serde(skip_serializing_if = "Option::is_none")]
    status: Option<String>,
    /// Built-in sound effect to play.
    #[serde(skip_serializing_if = "Option::is_none")]
    sound: Option<SoundEffect>,
    /// File viewer response.
    #[serde(skip_serializing_if = "Option::is_none")]
    preview: Option<Preview>,
    /// Builder data for a bundled extension.
    #[serde(skip_serializing_if = "Option::is_none")]
    builder_collection: Option<BuilderCollection>,
    #[serde(skip_serializing_if = "Option::is_none")]
    visitors: Option<Vec<Visitor>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    open_local_page: Option<bool>,
}

impl Reply {
    /// Start a reply with no effects.
    #[must_use]
    pub const fn new() -> Self {
        Self {
            notice: None,
            status: None,
            sound: None,
            preview: None,
            builder_collection: None,
            visitors: None,
            open_local_page: None,
        }
    }

    /// Set a notification. The game displays up to 140 characters.
    #[must_use]
    pub fn notice(mut self, text: impl Into<String>) -> Self {
        self.notice = Some(text.into());
        self
    }

    /// Set the HUD line. The game displays up to 80 characters.
    #[must_use]
    pub fn status(mut self, text: impl Into<String>) -> Self {
        self.status = Some(text.into());
        self
    }

    /// Clear the plugin's existing HUD line.
    #[must_use]
    pub fn clear_status(self) -> Self {
        self.status(String::new())
    }

    /// Play a built-in sound.
    #[must_use]
    pub const fn sound(mut self, sound: SoundEffect) -> Self {
        self.sound = Some(sound);
        self
    }

    /// Send a text preview or error to the file viewer.
    #[must_use]
    pub fn preview(mut self, preview: Preview) -> Self {
        self.preview = Some(preview);
        self
    }

    /// Supply Builder data in a bundled extension's `Enabled` event.
    #[must_use]
    pub const fn builder_collection(mut self, collection: BuilderCollection) -> Self {
        self.builder_collection = Some(collection);
        self
    }

    /// Replace the plugin's visible visitor list with up to four entries.
    #[must_use]
    pub fn visitors(mut self, visitors: Vec<Visitor>) -> Self {
        self.visitors = Some(visitors);
        self
    }

    /// Open the manifest's approved local page after the player runs its command.
    #[must_use]
    pub const fn open_local_page(mut self) -> Self {
        self.open_local_page = Some(true);
        self
    }
}

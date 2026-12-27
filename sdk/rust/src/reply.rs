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

/// Effects that Nooken may apply after one event.
///
/// Effects can be combined. Nooken applies each permitted effect and uses the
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
}

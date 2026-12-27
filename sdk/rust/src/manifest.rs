//! The closed sets used by Nooken plugin manifests.

use serde::{Deserialize, Serialize};

/// A recurring event a package can subscribe to in `plugin.json`.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Subscription {
    /// The player entered a different area.
    AreaEntered,
    /// The player interacted with an island item.
    ItemUsed,
    /// The host's periodic tick.
    Interval,
    /// The player completed a walking drag.
    WalkingPathDrawn,
}

/// A capability the player can grant a plugin in Nooken.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Permission {
    /// Show notifications on the island.
    Notifications,
    /// Show or clear a line on the island HUD.
    Hud,
    /// Receive aggregate CPU, memory, and disk readings.
    SystemMetrics,
    /// Read a bounded prefix when the player opens a file preview.
    FilePreview,
    /// Receive points from a completed walking drag.
    WalkingPath,
    /// Play a built-in sound effect.
    SoundEffects,
    /// Override another plugin's palette.
    ThemeOverrides,
    /// Style the game's shared interface from a dedicated theme package.
    HostTheme,
}

/// The manifest array that declares a contribution.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ContributionGroup {
    /// Actions players can run from the plugin entry.
    Commands,
    /// Placeable scenery and objects.
    Models,
    /// Static placeable characters.
    Characters,
    /// Character choices controlled by the player.
    PlayableCharacters,
    /// Assets attached to a player socket.
    Wearables,
    /// Viewers for files opened by the player.
    Viewers,
}

/// The attachment point for a wearable contribution.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum WearableSocket {
    /// The character's left wrist.
    LeftWrist,
    /// The character's right wrist.
    RightWrist,
    /// The character's head.
    Head,
}

#[cfg(test)]
mod tests {
    //! Lock in the host manifest's spelling for each SDK enum.

    use super::{ContributionGroup, Permission, Subscription, WearableSocket};
    use serde_json::{json, to_value};

    /// Check each type against every entry the ZIP loader accepts.
    #[test]
    fn manifest_names_match_the_plugin_api() {
        let subscriptions = [
            Subscription::AreaEntered,
            Subscription::ItemUsed,
            Subscription::Interval,
            Subscription::WalkingPathDrawn,
        ];
        assert_eq!(
            to_value(subscriptions).unwrap(),
            json!(["area_entered", "item_used", "interval", "walking_path_drawn"])
        );

        let permissions = [
            Permission::Notifications,
            Permission::Hud,
            Permission::SystemMetrics,
            Permission::FilePreview,
            Permission::WalkingPath,
            Permission::SoundEffects,
            Permission::ThemeOverrides,
            Permission::HostTheme,
        ];
        assert_eq!(
            to_value(permissions).unwrap(),
            json!([
                "notifications",
                "hud",
                "system_metrics",
                "file_preview",
                "walking_path",
                "sound_effects",
                "theme_overrides",
                "host_theme"
            ])
        );

        let groups = [
            ContributionGroup::Commands,
            ContributionGroup::Models,
            ContributionGroup::Characters,
            ContributionGroup::PlayableCharacters,
            ContributionGroup::Wearables,
            ContributionGroup::Viewers,
        ];
        assert_eq!(
            to_value(groups).unwrap(),
            json!(["commands", "models", "characters", "playable_characters", "wearables", "viewers"])
        );

        let sockets = [WearableSocket::LeftWrist, WearableSocket::RightWrist, WearableSocket::Head];
        assert_eq!(to_value(sockets).unwrap(), json!(["left_wrist", "right_wrist", "head"]));
    }
}

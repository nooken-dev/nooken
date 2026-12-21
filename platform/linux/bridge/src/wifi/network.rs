//! Wi-Fi network identity and the game-facing row built from a service snapshot.

use serde_json::{Value, json};

/// Security modes supported by the system service adapters.
///
/// Variant order preserves the ordering of the original wire labels in `NetworkManager`'s ordered map.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub(super) enum Security {
    /// Enterprise authentication.
    Enterprise,
    /// Opportunistic Wireless Encryption without a password.
    EnhancedOpen,
    /// An unencrypted network without a password.
    Open,
    /// WEP authentication.
    Wep,
    /// WPA personal authentication, including WPA2 and WPA3.
    Wpa,
}

impl Security {
    /// Returns the legacy label used in displayed rows and opaque selection IDs.
    fn label(self) -> &'static str {
        match self {
            Self::Enterprise => "802.1X",
            Self::EnhancedOpen => "OWE",
            Self::Open => "Open",
            Self::Wep => "WEP",
            Self::Wpa => "WPA",
        }
    }

    /// Reports whether joining a network requires authentication.
    fn secure(self) -> bool {
        !matches!(self, Self::Open | Self::EnhancedOpen)
    }
}

/// The advertised name and authentication mode that identify a group of access points.
#[derive(PartialEq, Eq, PartialOrd, Ord)]
pub(super) struct NetworkDescription {
    /// Service-provided SSID as shown in the game.
    name: String,
    /// The supported authentication mode reported by the service.
    security: Security,
}

impl NetworkDescription {
    /// Validates the service's SSID before it can appear in the game or a selection ID.
    pub(super) fn new(name: &str, security: Security) -> Option<Self> {
        if name.is_empty() || name.len() > 32 || name.chars().any(char::is_control) {
            return None;
        }

        Some(Self {
            name: name.to_owned(),
            security,
        })
    }
}

/// The service's current observation of a reachable network.
pub(super) struct AccessPoint {
    /// The selected BSSID for `NetworkManager` or Network object path for iwd.
    pub(super) target: String,
    /// Whether this access point supplies the current connection.
    pub(super) connected: bool,
    /// Signal strength as a percentage from 0 to 100.
    pub(super) signal: u8,
}

/// A network must have a reachable service target or a saved service profile.
pub(super) enum NetworkIdentity {
    /// An observed network without a saved profile.
    Observed(AccessPoint),
    /// A remembered network that is still selectable when out of range.
    Saved {
        /// The `NetworkManager` profile UUID or iwd `KnownNetwork` object path.
        profile: String,
        /// The chosen access point, when this profile's network is in range.
        access_point: Option<AccessPoint>,
    },
}

impl NetworkIdentity {
    /// Returns the durable profile identifier when saved, or the observed target when unsaved.
    fn key(&self) -> &str {
        match self {
            Self::Observed(access_point) => &access_point.target,
            Self::Saved { profile, .. } => profile,
        }
    }

    /// Returns the reachable access point, if one is currently visible.
    pub(super) fn access_point(&self) -> Option<&AccessPoint> {
        match self {
            Self::Observed(access_point) => Some(access_point),
            Self::Saved { access_point, .. } => access_point.as_ref(),
        }
    }

    /// Returns the service identifier for a saved profile.
    pub(super) fn profile(&self) -> Option<&str> {
        match self {
            Self::Observed(_) => None,
            Self::Saved { profile, .. } => Some(profile),
        }
    }

    /// Prefers an active access point, then the stronger signal, while retaining the saved profile ID.
    pub(super) fn observe(&mut self, next: AccessPoint) {
        let prefer_next = self
            .access_point()
            .is_none_or(|current| next.connected || (!current.connected && next.signal > current.signal));

        if prefer_next {
            match self {
                Self::Observed(access_point) => *access_point = next,
                Self::Saved { access_point, .. } => *access_point = Some(next),
            }
        }
    }
}

/// A named network with a selectable service identity.
pub(super) struct Network {
    /// Shared name and authentication of the network.
    pub(super) description: NetworkDescription,
    /// The service identity and any live access point.
    pub(super) identity: NetworkIdentity,
}

impl Network {
    /// Forms the existing opaque selection ID for this adapter and network.
    pub(super) fn id(&self, device: &str) -> String {
        let security = self.description.security.label();
        let key = self.identity.key();
        let name = &self.description.name;

        format!("{device}:{security}:{key}:{name}")
    }

    /// Reports whether this network supplies the adapter's active connection.
    pub(super) fn connected(&self) -> bool {
        self.identity.access_point().is_some_and(|access_point| access_point.connected)
    }

    /// Returns the recorded signal strength, or zero for a saved network out of range.
    fn signal(&self) -> u8 {
        self.identity.access_point().map_or(0, |access_point| access_point.signal)
    }

    /// Determines which password, if any, the transport needs to join this reachable network.
    ///
    /// # Errors
    /// Returns an error if an unsaved security mode requires system setup or a required password is missing or malformed.
    pub(super) fn password<'request>(&self, supplied: Option<&'request str>) -> Result<Option<&'request str>, String> {
        let security = self.description.security;

        if !security.secure() || self.identity.profile().is_some() {
            return Ok(None);
        }

        if security != Security::Wpa {
            return Err("Set up this network in your system Wi-Fi settings first.".into());
        }

        let password = supplied.ok_or("Enter the Wi-Fi password.")?;

        if !((8..=63).contains(&password.len()) || (password.len() == 64 && password.bytes().all(|byte| byte.is_ascii_hexdigit())))
            || password.chars().any(char::is_control)
        {
            return Err("Enter a valid Wi-Fi password.".into());
        }

        Ok(Some(password))
    }

    /// Builds the game-facing row using the existing IDs, labels and flags.
    fn row(&self, device: &str) -> Value {
        let security = self.description.security;

        json!({
            "id":self.id(device), "name":self.description.name, "connected":self.connected(),
            "saved":self.identity.profile().is_some(), "secure":security.secure(), "security":security.label(),
            "signal":self.signal(), "in_range":self.identity.access_point().is_some()
        })
    }
}

/// Sorts and serializes a successful Wi-Fi snapshot for the game.
pub(super) fn response(device: &str, mut networks: Vec<Network>) -> Value {
    networks.sort_by_key(|network| {
        (
            !network.connected(),
            network.identity.access_point().is_none(),
            network.identity.profile().is_none(),
            100 - network.signal(),
        )
    });

    let rows: Vec<_> = networks.iter().map(|network| network.row(device)).collect();

    json!({"available":true,"powered":true,"networks":rows})
}

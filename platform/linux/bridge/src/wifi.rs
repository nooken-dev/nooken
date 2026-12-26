//! Linux Wi-Fi. The system service owns profiles and credentials.
//! Each reply contains available, powered, networks and an optional message.
//! A row's opaque id is resolved against a fresh snapshot before any action.
//! Only saved rows can be forgotten, including rows with `in_range` = false.
//! The `connectivity` action only reads the system's internet check. It never
//! opens, fills in or stores anything for a network's sign-in page.
#[path = "wifi/network.rs"]
mod network;

use network::{AccessPoint, Network, NetworkDescription, NetworkIdentity, Security, response};
use serde_json::{Value, json};

use std::{
    collections::{BTreeMap, btree_map::Entry},
    time::{Duration, Instant},
};

/// Deadline for ordinary service queries and short operations.
const SHORT: Duration = Duration::from_secs(4);
/// Deadline for a connection using the system transport.
const CONNECT_TIMEOUT: Duration = Duration::from_secs(35);
/// Error for an unsuccessful join request.
const JOIN_FAILED: &str = "Could not join this Wi-Fi network. Check the password and try again.";
/// Error when the requested radio state cannot be reached or confirmed.
const POWER_FAILED: &str = "Could not change Wi-Fi power. Check the radio switch and system permissions.";
/// Message when the services report no Wi-Fi adapter.
const NO_ADAPTER: &str = "No Wi-Fi adapter is available.";
/// Message when the selected adapter has its radio turned off.
const DISABLED: &str = "Wi-Fi is turned off.";
/// Error when a requested selection no longer matches the available networks.
const REFRESH: &str = "This Wi-Fi network changed. Scan again and select it.";
/// Client used to query and operate the network manager.
const NMCLI: &str = "/usr/bin/nmcli";
const NM_DEVICES: &[&str] = &["-t", "-f", "DEVICE,TYPE,STATE,CON-UUID", "device", "status"];
/// A bounded system command supplied by the bridge or a test transport.
type Command<'transport> = &'transport dyn Fn(&str, &[&str], Option<&[u8]>, Duration) -> Result<String, String>;

/// A request from the game's Wi-Fi controls.
enum Request<'request> {
    /// Read the system's internet check without touching the radio.
    Connectivity,
    /// Read the current radio and network state.
    Status,
    /// Request a new scan, then read the radio and network state.
    Scan,
    /// Change radio power and verify the result.
    Power {
        /// Whether to turn the radio on.
        enabled: bool,
    },
    /// Operate on a row matched against the fresh network snapshot.
    Network {
        /// The caller may supply no ID. Availability and power take precedence over that error.
        identifier: Option<&'request str>,
        /// The requested network action.
        action: NetworkAction<'request>,
    },
}

/// A Wi-Fi operation requiring a fresh selection in the active adapter.
enum NetworkAction<'request> {
    /// Join the selected network using a new password when the service needs it.
    Connect {
        /// The supplied credential is checked only when the selected network requires it.
        password: Option<&'request str>,
    },
    /// End the selected network's current connection.
    Disconnect,
    /// Delete the selected network's saved profile.
    Forget,
}

impl NetworkAction<'_> {
    /// Applies one requested change to a network in the adapter's current snapshot.
    ///
    /// # Errors
    /// Returns a status, credential or transport error if the selected operation cannot complete.
    fn apply(self, adapter: &Adapter<'_>, network: &Network, command: Command<'_>) -> Result<(), String> {
        let device = adapter.device();

        match self {
            Self::Connect { password } => {

                let access_point = network.identity.access_point().ok_or("This Wi-Fi network is out of range.")?;
                let password = network.password(password)?;

                match adapter {
                    Adapter::Iwd { .. } => iwd_agent::connect(&access_point.target, password)?,

                    Adapter::NetworkManager { .. } => {
                        network_manager_connect(command, device, &access_point.target, network.identity.profile(), password)?;
                    }
                }

            }

            Self::Disconnect => {

                if !network.connected() {
                    return Err("This Wi-Fi network is not connected.".into());
                }

                match adapter {
                    Adapter::Iwd { .. } => iwd(command, &["call", IWD, device, STATION, "Disconnect"])?,
                    Adapter::NetworkManager { .. } => command(NMCLI, &["device", "disconnect", device], None, SHORT)?,
                };

            }

            Self::Forget => {

                let profile = network.identity.profile().ok_or("This Wi-Fi network is not saved.")?;

                match adapter {
                    Adapter::Iwd { .. } => iwd(command, &["call", IWD, profile, KNOWN, "Forget"])?,
                    Adapter::NetworkManager { .. } => command(NMCLI, &["connection", "delete", "uuid", profile], None, SHORT)?,
                };

            }
        }

        Ok(())
    }
}

impl<'request> Request<'request> {
    /// Decodes the requested action, borrowing selection fields until the adapter can validate them.
    ///
    /// # Errors
    /// Rejects unknown actions and non-boolean or missing power settings without querying the service.
    fn parse(arguments: &'request Value) -> Result<Self, String> {
        let network = |action| Self::Network {
            identifier: arguments["id"].as_str(),
            action,
        };

        match arguments["action"].as_str() {
            Some("connectivity") => Ok(Self::Connectivity),
            Some("status") => Ok(Self::Status),
            Some("scan") => Ok(Self::Scan),

            Some("power") => Ok(Self::Power {
                enabled: arguments["enabled"].as_bool().ok_or("Choose a Wi-Fi power state.")?,
            }),

            Some("connect") => Ok(network(NetworkAction::Connect {
                password: arguments["password"].as_str(),
            })),

            Some("disconnect") => Ok(network(NetworkAction::Disconnect)),
            Some("forget") => Ok(network(NetworkAction::Forget)),
            _ => Err("Unknown Wi-Fi action.".into()),
        }
    }
}

/// Builds the game reply for a missing service, adapter, or hardware radio.
fn unavailable(message: &str) -> Value {
    json!({"available":false,"powered":false,"networks":[],"message":message})
}

/// Runs a Godot Wi-Fi request with the bridge's command transport.
///
/// # Errors
/// Returns an invalid request, service failure or rejected network operation.
pub(crate) fn run(arguments: &Value) -> Result<Value, String> {
    execute(arguments, &crate::wireless::command)
}

/// Decodes one wire request and runs it through the supplied transport.
///
/// # Errors
/// Propagates validation and operating system errors from the requested action.
fn execute(arguments: &Value, command: Command<'_>) -> Result<Value, String> {
    match Request::parse(arguments)? {
        Request::Connectivity => Ok(connectivity(command)),
        request => dispatch(request, command),
    }
}

/// Reads the cached internet check for the Wi-Fi profile used by Connectivity.
fn connectivity(command: Command<'_>) -> Value {
    let Ok(devices) = command(NMCLI, NM_DEVICES, None, SHORT) else {
        return json!({"connectivity": "unknown"});
    };

    let Some((device, profile)) = network_manager_device(&devices).filter(|(_, profile)| !profile.is_empty() && *profile != "--") else {
        return json!({"connectivity": "none", "profile": ""});
    };

    let result = |state| json!({"connectivity": state, "profile": profile});
    let fields = [
        "-g",
        "GENERAL.IP4-CONNECTIVITY,GENERAL.IP6-CONNECTIVITY,GENERAL.CON-UUID",
        "device",
        "show",
        device,
    ];

    let Ok(reply) = command(NMCLI, &fields, None, SHORT) else {
        return result("unknown");
    };

    let mut lines = reply.lines();
    let mut state = [None; 2];

    for value in &mut state {
        *value = lines.next().and_then(|line| line.split_whitespace().next());
    }

    // The active profile can change between the adapter lookup and this read.
    if lines.next() != Some(profile) {
        return result("unknown");
    }

    // NetworkManager reports the numeric NMConnectivityState before its label.
    // A usable IP family takes precedence over a captive or limited one.
    result(if state.contains(&Some("4")) {
        "full"
    } else if state.contains(&Some("2")) {
        "portal"
    } else if state.contains(&Some("3")) {
        "limited"
    } else if state == [Some("1"); 2] {
        "none"
    } else {
        "unknown"
    })
}

/// Resolves the active adapter, snapshots its networks, and applies the requested operation if available.
///
/// # Errors
/// Propagates service failures and rejects stale selections or operations the selected network cannot perform.
fn dispatch(request: Request<'_>, command: Command<'_>) -> Result<Value, String> {
    // NetworkManager can itself be using iwd. Prefer its managed Wi-Fi
    // interface, leaving standalone iwd in control of unmanaged interfaces.
    let manager = command(NMCLI, NM_DEVICES, None, SHORT);

    let mut adapter = if let Some((device, active_profile)) = manager.as_deref().ok().and_then(network_manager_device) {
        Adapter::NetworkManager { device, active_profile }
    } else {

        let objects = match iwd_objects(command) {
            Ok(objects) => objects,
            Err(_) if manager.is_ok() => return Ok(unavailable(NO_ADAPTER)),

            Err(_) => {
                return Ok(unavailable("Wi-Fi needs NetworkManager with nmcli or iwd with busctl."));
            }
        };

        let Some(device) = iwd_device(&objects) else {
            return Ok(unavailable(NO_ADAPTER));
        };

        Adapter::Iwd { device, objects }

    };

    if let Request::Power { enabled } = request {
        adapter.set_power(command, enabled)?;
    }

    let scan = matches!(request, Request::Scan);

    let networks = match (adapter.snapshot(command, scan)?, &request) {
        (RadioSnapshot::HardwareBlocked, _) => return Ok(unavailable("Wi-Fi is blocked by the hardware radio switch.")),
        (RadioSnapshot::PoweredOff, Request::Power { enabled: true })
        | (RadioSnapshot::PoweredOn(_), Request::Power { enabled: false }) => return Err(POWER_FAILED.into()),
        (RadioSnapshot::PoweredOff, _) => return Ok(json!({"available":true,"powered":false,"networks":[],"message":DISABLED})),
        (RadioSnapshot::PoweredOn(networks), _) => networks,
    };

    let device = adapter.device();

    let Request::Network { identifier, action } = request else {
        return Ok(response(device, networks));
    };

    let identifier = identifier.ok_or(REFRESH)?;
    let network = networks.iter().find(|network| network.id(device) == identifier).ok_or(REFRESH)?;

    action.apply(&adapter, network, command)?;

    dispatch(Request::Status, command)
}

/// The observed power and network state of an available adapter.
enum RadioSnapshot {
    /// A physical switch prevents the adapter from operating.
    HardwareBlocked,
    /// The service manages the device but its radio is off.
    PoweredOff,
    /// The radio is on and supplied a network snapshot, which can be empty.
    PoweredOn(Vec<Network>),
}

/// The service managing the selected Wi-Fi device and its current selection metadata.
enum Adapter<'snapshot> {
    /// An interface managed by `NetworkManager`.
    NetworkManager {
        /// Network interface name reported by `NetworkManager`.
        device: &'snapshot str,
        /// Currently active profile UUID, which is empty for a disconnected interface.
        active_profile: &'snapshot str,
    },
    /// A station managed directly by iwd.
    Iwd {
        /// D-Bus path of the selected station.
        device: String,
        /// The station, adapter and network objects from iwd's `ObjectManager`.
        objects: Value,
    },
}

impl Adapter<'_> {
    /// Returns the service's adapter identifier for requests and selection IDs.
    fn device(&self) -> &str {
        match self {
            Self::NetworkManager { device, .. } => device,
            Self::Iwd { device, .. } => device,
        }
    }

    /// Reads power and snapshots the visible and saved networks when the radio is on.
    ///
    /// # Errors
    /// Propagates invalid service replies and failures to read the radio or collect networks.
    fn snapshot(&self, command: Command<'_>, scan: bool) -> Result<RadioSnapshot, String> {
        match self {
            Self::NetworkManager { device, active_profile } => {

                let radio = command(NMCLI, &["-t", "-f", "WIFI-HW,WIFI", "general", "status"], None, SHORT)?;
                let (hardware, software) = radio.trim().split_once(':').ok_or("Cannot read Wi-Fi power.")?;

                if hardware == "disabled" {
                    return Ok(RadioSnapshot::HardwareBlocked);
                }

                if software == "enabled" {
                    return network_manager_networks(command, device, active_profile, scan).map(RadioSnapshot::PoweredOn);
                }

                Ok(RadioSnapshot::PoweredOff)

            }

            Self::Iwd { device, objects } => {

                if objects[device.as_str()][DEVICE]["Powered"]["data"] == true {
                    return iwd_networks(command, device, objects, scan).map(RadioSnapshot::PoweredOn);
                }

                Ok(RadioSnapshot::PoweredOff)

            }
        }
    }

    /// Requests a radio power change through the service that owns the selected device.
    ///
    /// # Errors
    /// Returns the power error if the service rejects the operation or cannot identify its adapter.
    fn set_power(&mut self, command: Command<'_>, enabled: bool) -> Result<(), String> {
        match self {
            Self::NetworkManager { .. } => {
                command(NMCLI, &["radio", "wifi", if enabled { "on" } else { "off" }], None, SHORT).map_err(|_| POWER_FAILED)?;
            }

            Self::Iwd { device, objects } => {

                let adapter = &objects[device.as_str()][DEVICE]["Adapter"]["data"];

                if enabled
                    && let Some(path) = adapter.as_str()
                    && objects[path][ADAPTER]["Powered"]["data"] == false
                {
                    iwd(command, &["set-property", IWD, path, ADAPTER, "Powered", "b", "true"]).map_err(|_| POWER_FAILED)?;
                }

                iwd(
                    command,
                    &[
                        "set-property",
                        IWD,
                        device,
                        DEVICE,
                        "Powered",
                        "b",
                        if enabled { "true" } else { "false" },
                    ],
                )
                .map_err(|_| POWER_FAILED)?;
                *objects = iwd_objects(command)?;

            }
        }

        Ok(())
    }
}

/// Selects a `NetworkManager`-managed Wi-Fi device and its current profile UUID.
fn network_manager_device(devices: &str) -> Option<(&str, &str)> {
    devices
        .lines()
        .filter_map(|line| {

            let mut fields = line.split(':');
            let device = fields.next()?;
            let kind = fields.next()?;
            let state = fields.next()?;
            let active = fields.next()?;

            (kind == "wifi" && state != "unmanaged" && !device.starts_with('-')).then_some((device, active, state))

        })
        .max_by_key(|(_, _, state)| (state.starts_with("connected"), *state != "unavailable"))
        .map(|(device, active, _)| (device, active))
}

/// Reads `NetworkManager`'s saved and reachable networks and selects one access point for each network.
///
/// # Errors
/// Propagates a failure to list access points or saved profiles.
fn network_manager_networks(command: Command<'_>, device: &str, active: &str, scan: bool) -> Result<Vec<Network>, String> {
    // SSID-HEX keeps colons, backslashes, newlines and option-like names
    // from changing the row structure. Only a BSSID or UUID goes back to nmcli.
    let observations = command(
        NMCLI,
        &[
            "-t",
            "-e",
            "no",
            "-f",
            "IN-USE,SSID-HEX,SIGNAL,SECURITY,BSSID",
            "device",
            "wifi",
            "list",
            "ifname",
            device,
            "--rescan",
            if scan { "yes" } else { "no" },
        ],
        None,
        if scan { Duration::from_secs(15) } else { SHORT },
    )?;
    let mut networks = network_manager_profiles(command, active)?;

    for (description, access_point) in observations.lines().filter_map(network_manager_access_point) {
        // Multiple access points can advertise the same network. Prefer the
        // one already in use, otherwise keep the strongest signal.
        match networks.entry(description) {
            Entry::Occupied(mut entry) => entry.get_mut().observe(access_point),

            Entry::Vacant(entry) => {
                entry.insert(NetworkIdentity::Observed(access_point));
            }
        }
    }

    Ok(networks
        .into_iter()
        .map(|(description, identity)| Network { description, identity })
        .collect())
}

/// `NetworkManager` groups profiles and access points by advertised name and security mode.
type NetworksByDescription = BTreeMap<NetworkDescription, NetworkIdentity>;

/// Reads non-secret settings for saved Wi-Fi profiles, preferring the active profile for each network.
///
/// # Errors
/// Propagates a failure to list connections or read their settings from `NetworkManager`.
fn network_manager_profiles(command: Command<'_>, active: &str) -> Result<NetworksByDescription, String> {
    let saved = command(NMCLI, &["-t", "-f", "UUID,TYPE", "connection", "show"], None, SHORT)?;
    // Profile display names can be edited independently of SSIDs. Request
    // only the needed non-secret fields for Wi-Fi profiles in a single call.
    let mut arguments = vec![
        "-t",
        "-e",
        "no",
        "-f",
        "connection.uuid,802-11-wireless.ssid,802-11-wireless-security.key-mgmt,802-11-wireless.mode",
        "connection",
        "show",
    ];
    let mut uuids = vec![];

    for line in saved.lines() {
        if let Some((uuid, "802-11-wireless" | "wifi")) = line.split_once(':')
            && uuid.len() == 36
            && uuid.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-')
        {
            uuids.push(uuid);
        }
    }

    let mut profiles = BTreeMap::new();

    if uuids.is_empty() {
        return Ok(profiles);
    }

    arguments.extend(uuids.iter().flat_map(|&uuid| ["uuid", uuid]));

    let details = command(NMCLI, &arguments, None, SHORT)?;

    for block in details.split("\n\n") {

        let field = |key| block.lines().find_map(|line| line.strip_prefix(key));

        let Some(uuid) = field("connection.uuid:") else {
            continue;
        };

        if !uuids.contains(&uuid) || field("802-11-wireless.mode:").is_some_and(|mode| !matches!(mode, "" | "infrastructure")) {
            continue;
        }

        let security = match field("802-11-wireless-security.key-mgmt:") {
            Some("wpa-psk" | "sae") => Security::Wpa,
            Some("wpa-eap" | "wpa-eap-suite-b-192" | "ieee8021x") => Security::Enterprise,
            Some("none") => Security::Wep,
            Some("owe") => Security::EnhancedOpen,
            Some("") | None => Security::Open,
            _ => continue,
        };

        if let Some(name) = field("802-11-wireless.ssid:")
            && let Some(description) = NetworkDescription::new(name, security)
            && (uuid == active || !profiles.contains_key(&description))
        {
            profiles.insert(
                description,
                NetworkIdentity::Saved {
                    profile: uuid.into(),
                    access_point: None,
                },
            );
        }

    }

    Ok(profiles)
}

/// Parses a valid access point row from `NetworkManager`'s terse Wi-Fi list output.
fn network_manager_access_point(line: &str) -> Option<(NetworkDescription, AccessPoint)> {
    let mut fields = line.splitn(5, ':');
    let connected = fields.next()? == "*";
    let ssid = fields.next()?;
    let signal = fields.next()?.parse::<u8>().ok()?.min(100);
    let security = fields.next()?;
    let bssid = fields.next()?;

    if bssid.len() != 17
        || !bssid
            .split(':')
            .all(|octet| octet.len() == 2 && octet.bytes().all(|byte| byte.is_ascii_hexdigit()))
        || ssid.len() > 64
        || !ssid.len().is_multiple_of(2)
        || !ssid.is_ascii()
    {
        return None;
    }

    let bytes = (0..ssid.len())
        .step_by(2)
        .map(|index| u8::from_str_radix(&ssid[index..index + 2], 16))
        .collect::<Result<Vec<_>, _>>()
        .ok()?;
    let name = String::from_utf8(bytes).ok()?;

    let security = match security {
        "" | "--" => Security::Open,
        "WEP" => Security::Wep,
        label if label.contains("802.1X") || label.contains("EAP") => Security::Enterprise,
        label if label.contains("OWE") => Security::EnhancedOpen,
        label if label.contains("WPA") => Security::Wpa,
        _ => return None,
    };

    let description = NetworkDescription::new(&name, security)?;

    Some((
        description,
        AccessPoint {
            target: bssid.into(),
            signal,
            connected,
        },
    ))
}

/// Joins a `NetworkManager` network by saved profile UUID or the selected BSSID.
///
/// # Errors
/// Returns a generic join error when `NetworkManager` rejects the operation, keeping credentials out of the reply.
fn network_manager_connect(
    command: Command<'_>,
    device: &str,
    bssid: &str,
    profile: Option<&str>,
    password: Option<&str>,
) -> Result<(), String> {
    let result = if let Some(uuid) = profile {
        command(
            NMCLI,
            &["--wait", "30", "connection", "up", "uuid", uuid, "ifname", device],
            None,
            CONNECT_TIMEOUT,
        )
    } else {

        let mut arguments = vec!["--wait", "30"];

        if password.is_some() {
            arguments.push("--ask");
        }

        arguments.extend(["device", "wifi", "connect", bssid, "ifname", device, "private", "yes"]);

        let input = password.map(|password| format!("{password}\n"));

        command(NMCLI, &arguments, input.as_deref().map(str::as_bytes), CONNECT_TIMEOUT)

    };

    result.map(|_| ()).map_err(|_| JOIN_FAILED.to_owned())
}

/// Service name on the system D-Bus.
const IWD: &str = "net.connman.iwd";
/// Interface for a Wi-Fi device and its power state.
const DEVICE: &str = "net.connman.iwd.Device";
/// Interface for client-mode scanning and connections.
const STATION: &str = "net.connman.iwd.Station";
/// Interface for the radio used by the selected device.
const ADAPTER: &str = "net.connman.iwd.Adapter";
/// Interface for a visible network and its active connection.
const NETWORK: &str = "net.connman.iwd.Network";
/// Interface for a saved network profile.
const KNOWN: &str = "net.connman.iwd.KnownNetwork";

/// Sends one busctl request to the running system iwd service without interactive authorization.
///
/// # Errors
/// Propagates the command transport error if the request cannot complete.
fn iwd(command: Command<'_>, arguments: &[&str]) -> Result<String, String> {
    let mut options = vec![
        "--system",
        "--json=short",
        "--auto-start=no",
        "--allow-interactive-authorization=no",
    ];

    options.extend_from_slice(arguments);
    command("/usr/bin/busctl", &options, None, SHORT)
}

/// Reads the data value in a JSON reply from iwd's system D-Bus service.
///
/// # Errors
/// Reports transport errors, invalid JSON, or missing reply data.
fn bus_reply(command: Command<'_>, arguments: &[&str]) -> Result<Value, String> {
    let mut reply: Value = serde_json::from_str(&iwd(command, arguments)?).map_err(|_| "Cannot read the Wi-Fi service reply.")?;

    reply
        .get_mut("data")
        .map(Value::take)
        .ok_or_else(|| "Missing Wi-Fi service reply.".into())
}

/// Reads the iwd `ObjectManager` snapshot before selecting a device or network.
///
/// # Errors
/// Propagates a reply error or reports a malformed `ObjectManager` result.
fn iwd_objects(command: Command<'_>) -> Result<Value, String> {
    let mut data = bus_reply(
        command,
        &["call", IWD, "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"],
    )?;

    data.get_mut(0)
        .filter(|objects| objects.is_object())
        .map(Value::take)
        .ok_or_else(|| "Cannot read iwd devices.".into())
}

/// Selects an iwd station by connection and then power state, returning its D-Bus path.
fn iwd_device(objects: &Value) -> Option<String> {
    objects
        .as_object()?
        .iter()
        .filter(|(_, object)| object[DEVICE]["Mode"]["data"] == "station" || object[STATION].is_object())
        .max_by_key(|(_, object)| {
            (
                object[STATION]["State"]["data"] == "connected",
                object[DEVICE]["Powered"]["data"] == true,
            )
        })
        .map(|(path, _)| path.clone())
}

/// Reads the selected iwd station's observed and remembered networks, optionally after a fresh scan.
///
/// # Errors
/// Propagates service and malformed snapshot errors, and reports an iwd scan timeout.
fn iwd_networks(command: Command<'_>, device: &str, objects: &Value, scan: bool) -> Result<Vec<Network>, String> {
    let refreshed;

    let objects = if scan {

        if objects[device][STATION]["Scanning"]["data"] != true {
            iwd(command, &["call", IWD, device, STATION, "Scan"])?;
        }

        let deadline = Instant::now() + Duration::from_secs(10);

        loop {

            std::thread::sleep(Duration::from_millis(200));

            if bus_reply(command, &["get-property", IWD, device, STATION, "Scanning"])? == false {
                break;
            }

            if Instant::now() >= deadline {
                return Err("The Wi-Fi scan timed out. Try again.".into());
            }

        }

        refreshed = iwd_objects(command)?;
        &refreshed

    } else {
        objects
    };

    let ordered = bus_reply(command, &["call", IWD, device, STATION, "GetOrderedNetworks"])?;
    let state = &objects[device][STATION]["State"]["data"];
    let mut networks = vec![];

    for pair in ordered[0].as_array().ok_or("Cannot read iwd networks.")? {

        let Some(path) = pair[0].as_str() else {
            continue;
        };

        let network = &objects[path][NETWORK];

        if network["Device"]["data"] != device {
            continue;
        }

        if let Some(description) = iwd_description(network) {

            // GetOrderedNetworks reports hundredths of dBm. Use -100..-50 dBm.
            let strength = pair[1].as_i64().unwrap_or(-10_000).clamp(-10_000, -5_000);
            #[expect(
                clippy::cast_possible_truncation,
                clippy::cast_sign_loss,
                reason = "The clamped signal maps to a percentage from 0 through 100."
            )]
            let signal = ((strength + 10_000) / 50) as u8;

            let access_point = AccessPoint {
                target: path.into(),
                connected: network["Connected"]["data"] == true && (state == "connected" || state == "roaming"),
                signal,
            };

            let identity = match network["KnownNetwork"]["data"].as_str() {
                Some(profile) => NetworkIdentity::Saved {
                    profile: profile.into(),
                    access_point: Some(access_point),
                },

                None => NetworkIdentity::Observed(access_point),
            };

            networks.push(Network { description, identity });

        }

    }

    for (path, interfaces) in objects.as_object().ok_or("Cannot read iwd profiles.")? {
        if let Some(description) = iwd_description(&interfaces[KNOWN])
            && !networks.iter().any(|network| network.identity.profile() == Some(path.as_str()))
        {

            let identity = NetworkIdentity::Saved {
                profile: path.clone(),
                access_point: None,
            };

            networks.push(Network { description, identity });

        }
    }

    Ok(networks)
}

/// Parses the common name and security properties of iwd Network and `KnownNetwork` objects.
fn iwd_description(properties: &Value) -> Option<NetworkDescription> {
    let name = properties["Name"]["data"].as_str()?;

    let security = match properties["Type"]["data"].as_str()? {
        "open" => Security::Open,
        "psk" => Security::Wpa,
        "8021x" => Security::Enterprise,
        "wep" => Security::Wep,
        _ => return None,
    };

    NetworkDescription::new(name, security)
}

// iwctl's passphrase flag exposes credentials in argv. Its interactive agent
// needs a terminal and can answer requests for other networks. Serve only one
// RequestPassphrase from the iwd owner for the selected object on a private bus
// connection instead. Closing the connection unregisters this temporary agent.
mod iwd_agent {
    use super::*;
    use libloading::Library;

    use std::{
        ffi::{CStr, CString, c_char, c_void},
        ptr::{null, null_mut},
    };

    type Handle = *mut c_void;
    type StringPointer = *const c_char;
    type Release = unsafe extern "C" fn(Handle) -> Handle;
    struct Owned(Handle, Release);

    impl Drop for Owned {
        /// Releases the single sd-bus reference held by this wrapper.
        fn drop(&mut self) {
            // SAFETY: each handle owns one reference and its corresponding
            // release function. All handles drop before the library.
            unsafe { (self.1)(self.0) };
        }
    }

    /// Joins the selected iwd network and handles at most one passphrase request on a private bus connection.
    ///
    /// # Errors
    /// Reports unsupported credentials, agent registration and transport failures, and timeout or rejection by iwd.
    pub(super) fn connect(network: &str, password: Option<&str>) -> Result<(), String> {
        const AGENT: &CStr = c"/puffinbay/wifi";
        const UNAVAILABLE: &str = "Wi-Fi authentication needs systemd's D-Bus library.";

        if password.is_some_and(|passphrase| !passphrase.is_ascii() || passphrase.len() > 63) {
            return Err("iwd accepts Wi-Fi passphrases of 8 to 63 printable ASCII characters.".into());
        }

        let path = CString::new(network).map_err(|_| JOIN_FAILED)?;
        let mut secret = password.map(CString::new).transpose().map_err(|_| JOIN_FAILED)?;

        // SAFETY: symbol types match <systemd/sd-bus.h>. The library stays
        // loaded throughout the call. No handle leaves this worker or is
        // shared. All C string inputs outlive the calls that use them.
        unsafe {

            let library = Library::new("libsystemd.so.0").map_err(|_| UNAVAILABLE)?;

            macro_rules! symbols {
                ($($name:ident($($arguments:tt)*) -> $return_type:ty;)*) => {
                    $(let $name = *library.get::<unsafe extern "C" fn($($arguments)*) -> $return_type>(
                        concat!("sd_bus_", stringify!($name)).as_bytes()
                    ).map_err(|_| UNAVAILABLE)?;)*
                };
            }

            symbols! {
                open_system(*mut Handle) -> i32;
                close_unref(Handle) -> Handle;
                message_unref(Handle) -> Handle;
                set_method_call_timeout(Handle, u64) -> i32;
                call_method(Handle, StringPointer, StringPointer, StringPointer, StringPointer, Handle, *mut Handle, StringPointer, ...) -> i32;
                message_get_sender(Handle) -> StringPointer;
                message_get_path(Handle) -> StringPointer;
                message_new_method_call(Handle, *mut Handle, StringPointer, StringPointer, StringPointer, StringPointer) -> i32;
                send(Handle, Handle, *mut u64) -> i32;
                process(Handle, *mut Handle) -> i32;
                wait(Handle, u64) -> i32;
                message_get_reply_cookie(Handle, *mut u64) -> i32;
                message_is_method_error(Handle, StringPointer) -> i32;
                message_is_method_call(Handle, StringPointer, StringPointer) -> i32;
                message_read(Handle, StringPointer, ...) -> i32;
                message_sensitive(Handle) -> i32;
                reply_method_return(Handle, StringPointer, ...) -> i32;
            }

            let mut bus = Owned(null_mut(), close_unref);
            let mut registered = Owned(null_mut(), message_unref);

            if open_system(&mut bus.0) < 0
                || set_method_call_timeout(bus.0, 3_000_000) < 0
                || call_method(
                    bus.0,
                    c"net.connman.iwd".as_ptr(),
                    c"/net/connman/iwd".as_ptr(),
                    c"net.connman.iwd.AgentManager".as_ptr(),
                    c"RegisterAgent".as_ptr(),
                    null_mut(),
                    &mut registered.0,
                    c"o".as_ptr(),
                    AGENT.as_ptr(),
                ) < 0
            {
                return Err("Could not register the Wi-Fi authentication agent with iwd.".into());
            }

            // The reply owns this unique D-Bus name for the whole loop.
            let owner = message_get_sender(registered.0);
            let mut request = Owned(null_mut(), message_unref);
            let mut cookie = 0;

            if owner.is_null()
                || message_new_method_call(
                    bus.0,
                    &mut request.0,
                    owner,
                    path.as_ptr(),
                    c"net.connman.iwd.Network".as_ptr(),
                    c"Connect".as_ptr(),
                ) < 0
                || send(bus.0, request.0, &mut cookie) < 0
            {
                return Err(JOIN_FAILED.into());
            }

            let deadline = Instant::now() + CONNECT_TIMEOUT;

            while Instant::now() < deadline {

                let mut message = Owned(null_mut(), message_unref);

                match process(bus.0, &mut message.0) {
                    ..0 => return Err(JOIN_FAILED.into()),

                    0 => {

                        let remaining = deadline.saturating_duration_since(Instant::now());

                        if wait(bus.0, remaining.as_micros() as u64) < 0 {
                            return Err(JOIN_FAILED.into());
                        }

                        continue;

                    }

                    _ => {}
                }

                // These borrowed strings are valid while the message is alive.
                if message.0.is_null()
                    || message_get_sender(message.0).is_null()
                    || CStr::from_ptr(message_get_sender(message.0)) != CStr::from_ptr(owner)
                {
                    continue;
                }

                let mut serial = 0;

                if message_get_reply_cookie(message.0, &mut serial) >= 0 && serial == cookie {
                    return if message_is_method_error(message.0, null()) == 0 {
                        Ok(())
                    } else {
                        Err(JOIN_FAILED.into())
                    };
                }

                let agent = c"net.connman.iwd.Agent".as_ptr();

                if message_is_method_call(message.0, agent, c"RequestPassphrase".as_ptr()) > 0 {

                    let mut requested: StringPointer = null();

                    if message_get_path(message.0).is_null()
                        || CStr::from_ptr(message_get_path(message.0)) != AGENT
                        || message_read(message.0, c"o".as_ptr(), &mut requested as *mut StringPointer) <= 0
                        || requested.is_null()
                        || CStr::from_ptr(requested) != path.as_c_str()
                    {
                        return Err(JOIN_FAILED.into());
                    }

                    let password = secret.take().ok_or("Forget this network and enter its password again.")?;

                    // sd-bus propagates this flag to replies and clears their payload on release.
                    if message_sensitive(message.0) < 0 || reply_method_return(message.0, c"s".as_ptr(), password.as_ptr()) < 0 {
                        return Err(JOIN_FAILED.into());
                    }

                } else if message_is_method_call(message.0, agent, null()) > 0 {
                    // Cancel, Release and enterprise-agent requests all end
                    // this attempt without sending any credentials.
                    return Err("Wi-Fi authentication stopped. Check the network in system settings.".into());
                }

            }

            Err("Joining this Wi-Fi network timed out.".into())

        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;

    #[test]
    fn unavailable_and_disabled_are_distinct() {
        let query = json!({"action":"status"});
        let missing = execute(&query, &|_, _, _, _| Err("missing".into())).unwrap();

        assert_eq!(missing["available"], false);

        assert!(missing["message"].as_str().unwrap().contains("iwd"));

        let absent = execute(&query, &|_, _, _, _| Ok(r#"{"data":[{}]}"#.into())).unwrap();

        assert_eq!(absent, unavailable(NO_ADAPTER));

        let off = execute(&query, &|program, args, _, _| {

            assert_eq!(program, NMCLI);

            if args.contains(&"device") {
                Ok("wlan0:wifi:unavailable:\n".into())
            } else {
                Ok("enabled:disabled\n".into())
            }

        })
        .unwrap();

        assert_eq!(off["available"], true);
        assert_eq!(off["powered"], false);
        assert_eq!(off["networks"], json!([]));

        for bad in [json!({"action":"shell"}), json!({"action":"power","enabled":"false"})] {
            assert!(execute(&bad, &|_, _, _, _| panic!("invalid request reached a radio")).is_err());
        }
    }

    #[test]
    fn connectivity_reads_the_active_wifi_profile() {
        let devices = "eth0:ethernet:connected:wired\nwlan0:wifi:connected:hotel\n";

        for (properties, state) in [
            ("2 (portal)\n0 (unknown)\nhotel\n", "portal"),
            ("2 (portal)\n4 (full)\nhotel\n", "full"),
            ("3 (limited)\n0 (unknown)\nhotel\n", "limited"),
            ("1 (none)\n1 (none)\nhotel\n", "none"),
            ("2 (portal)\n0 (unknown)\nnew-profile\n", "unknown"),
        ] {

            let result = connectivity(&|program, args, input, _| {

                assert_eq!(program, NMCLI);

                assert!(input.is_none());

                if args == NM_DEVICES {
                    return Ok(devices.into());
                }

                assert_eq!(
                    args,
                    [
                        "-g",
                        "GENERAL.IP4-CONNECTIVITY,GENERAL.IP6-CONNECTIVITY,GENERAL.CON-UUID",
                        "device",
                        "show",
                        "wlan0"
                    ]
                );

                Ok(properties.into())

            });

            assert_eq!(result, json!({"connectivity": state, "profile": "hotel"}));

        }

        let wired = connectivity(&|_, args, _, _| {

            assert_eq!(args, NM_DEVICES);

            Ok("eth0:ethernet:connected:wired\nwlan0:wifi:disconnected:\n".into())

        });

        assert_eq!(wired, json!({"connectivity": "none", "profile": ""}));
        assert_eq!(
            connectivity(&|_, _, _, _| Err("missing".into())),
            json!({"connectivity": "unknown"})
        );
    }

    #[test]
    fn missing_network_selection_is_checked_after_adapter_state() {
        let request = json!({"action":"connect", "id":123, "password":"short"});
        let unavailable = execute(&request, &|_, _, _, _| Err("missing".into())).unwrap();

        assert_eq!(unavailable["available"], false);

        let off = execute(&request, &|_, arguments, _, _| match arguments {
            [.., "device", "status"] => Ok("wlan0:wifi:unavailable:\n".into()),
            [.., "general", "status"] => Ok("enabled:disabled\n".into()),
            _ => panic!("a powered-off adapter has no selectable networks"),
        })
        .unwrap();

        assert_eq!(off["message"], DISABLED);

        let enabled = execute(&request, &|_, arguments, _, _| match arguments {
            [.., "device", "status"] => Ok("wlan0:wifi:disconnected:\n".into()),
            [.., "general", "status"] => Ok("enabled:enabled\n".into()),
            [.., "device", "wifi", "list", "ifname", "wlan0", "--rescan", "no"] | [.., "connection", "show"] => Ok(String::new()),
            _ => panic!("a missing selection must stop before a mutation"),
        });

        assert_eq!(enabled.unwrap_err(), REFRESH);
    }

    #[test]
    fn iwd_reads_signals_and_uses_service_paths_for_mutations() {
        let powered = Cell::new(true);
        let connected = Cell::new(true);
        let remembered = Cell::new(true);
        let scanned = Cell::new(false);

        let command = |program: &str, args: &[&str], input: Option<&[u8]>, _: Duration| {

            assert!(input.is_none());

            if program == NMCLI {
                return Ok("wlan0:wifi:unmanaged:\n".into());
            }

            assert_eq!(program, "/usr/bin/busctl");

            match *args.last().unwrap() {
                "GetManagedObjects" => {

                    let mut objects = json!({
                        "/dev": {
                            (DEVICE):{"Powered":{"data":powered.get()},"Mode":{"data":"station"}},
                            (STATION):{"State":{"data":if connected.get() {"connected"} else {"disconnected"}}}
                        },
                        "/ap":{(NETWORK):{
                            "Name":{"data":"Café: Wi-Fi"},"Type":{"data":"psk"},"Device":{"data":"/dev"},
                            "Connected":{"data":connected.get()},"KnownNetwork":{"data":"/known"}
                        }},
                        "/known":{(KNOWN):{"Name":{"data":"Café: Wi-Fi"},"Type":{"data":"psk"}}},
                    });

                    if remembered.get() {
                        objects["/old"] = json!({(KNOWN):{"Name":{"data":"Old"},"Type":{"data":"open"}}});
                    }

                    Ok(json!({"data":[objects]}).to_string())

                }

                "GetOrderedNetworks" => Ok(r#"{"data":[[["/ap",-6750],["/gone",-9000]]]}"#.into()),

                "Scan" => {

                    scanned.set(true);
                    Ok(String::new())

                }

                "Scanning" => Ok(r#"{"data":false}"#.into()),

                "Disconnect" => {

                    assert!(args.contains(&"/dev"));

                    connected.set(false);
                    Ok(String::new())

                }

                "Forget" => {

                    assert!(args.contains(&"/old"));

                    remembered.set(false);
                    Ok(String::new())

                }

                "false" => {

                    assert!(args.contains(&"Powered"));

                    powered.set(false);
                    Ok(String::new())

                }

                _ => panic!("unexpected iwd command"),
            }

        };

        let initial = execute(&json!({"action":"scan"}), &command).unwrap();

        assert!(scanned.get());

        let rows = initial["networks"].as_array().unwrap();

        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0]["connected"], true);
        assert_eq!(rows[0]["signal"], 65);
        assert_eq!(rows[0]["saved"], true);
        assert_eq!(rows[0]["id"], "/dev:WPA:/known:Café: Wi-Fi");
        assert_eq!(rows[1]["in_range"], false);
        assert_eq!(rows[1]["id"], "/dev:Open:/old:Old");

        assert!(execute(&json!({"action":"disconnect","id":rows[1]["id"]}), &command).is_err());
        assert!(execute(&json!({"action":"forget","id":"/dev"}), &command).is_err());

        let after = execute(&json!({"action":"disconnect","id":rows[0]["id"]}), &command).unwrap();

        assert_eq!(after["networks"][0]["connected"], false);

        let forgotten = execute(&json!({"action":"forget","id":rows[1]["id"]}), &command).unwrap();

        assert_eq!(forgotten["networks"].as_array().unwrap().len(), 1);

        let off = execute(&json!({"action":"power","enabled":false}), &command).unwrap();

        assert_eq!(off["powered"], false);
    }

    #[test]
    fn network_manager_prefers_connected_access_point_and_activates_by_uuid() {
        const ID: &str = "8dc20531-cf31-41fe-a0b2-471c04d89eec";

        let activated = Cell::new(false);

        let command = |program: &str, args: &[&str], input: Option<&[u8]>, _: Duration| {

            assert_eq!(program, NMCLI);

            assert!(input.is_none());

            if args.contains(&"up") {

                assert!(args.windows(2).any(|pair| pair == ["uuid", ID]));

                activated.set(true);
                return Ok(String::new());

            }

            if args.contains(&"list") {

                let active = if activated.get() { "*" } else { " " };

                return Ok(format!(
                    "{active}:43613A665C6565:40:WPA2:00:11:22:33:44:55\n\
                      :43613A665C6565:95:WPA2 WPA3:00:11:22:33:44:56\n\
                      :43613A665C6565:72::00:11:22:33:44:57\n\
                      ::70::00:11:22:33:44:58\n"
                ));

            }

            if args.contains(&"device") {
                return Ok(format!("eth0:ethernet:connected:\nwlan0:wifi:connected:{ID}\n"));
            }

            if args.contains(&"general") {
                return Ok("enabled:enabled\n".into());
            }

            if args.contains(&"UUID,TYPE") {
                return Ok(format!("{ID}:802-11-wireless\n"));
            }

            assert!(args.contains(&ID));

            Ok(format!(
                "connection.uuid:{ID}\n802-11-wireless.ssid:Ca:f\\ee\n802-11-wireless-security.key-mgmt:wpa-psk\n"
            ))

        };

        let initial = execute(&json!({"action":"status"}), &command).unwrap();
        let rows = initial["networks"].as_array().unwrap();

        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0]["name"], r"Ca:f\ee");
        assert_eq!(rows[0]["saved"], true);
        assert_eq!(rows[0]["id"], format!(r"wlan0:WPA:{ID}:Ca:f\ee"));
        assert_eq!(rows[0]["signal"], 95);
        assert_eq!(rows[1]["secure"], false);
        assert_eq!(rows[1]["saved"], false);
        assert_eq!(rows[1]["id"], r"wlan0:Open:00:11:22:33:44:57:Ca:f\ee");

        let result = execute(&json!({"action":"connect","id":rows[0]["id"]}), &command).unwrap();

        assert_eq!(result["networks"][0]["signal"], 40);
        assert_eq!(result["networks"][0]["connected"], true);
    }

    #[test]
    fn new_password_only_travels_over_private_stdin_and_errors_are_redacted() {
        let row = |security| Network {
            description: NetworkDescription::new("--help", security).unwrap(),
            identity: NetworkIdentity::Observed(AccessPoint {
                target: "11:22:33:44:55:66".into(),
                connected: false,
                signal: 0,
            }),
        };

        let personal = row(Security::Wpa);

        for invalid in ["short", "first\nsecond", "invalid\0input"] {
            assert!(personal.password(Some(invalid)).is_err());
        }

        let request = json!({"password":"example $' test"});
        let supplied = request["password"].as_str();

        let result = network_manager_connect(
            &|program, args, input, _| {

                assert_eq!(program, NMCLI);

                assert!(args.contains(&"--ask"));
                assert!(!args.contains(&"--help"));
                assert!(!args.join(" ").contains("example"));

                assert_eq!(input, Some("example $' test\n".as_bytes()));

                Err(request.to_string())

            },
            "wlan0",
            &personal.identity.access_point().unwrap().target,
            None,
            personal.password(supplied).unwrap(),
        );

        assert_eq!(result.unwrap_err(), JOIN_FAILED);

        for unsupported in [Security::Enterprise, Security::Wep] {
            assert!(row(unsupported).password(supplied).is_err());
        }

        assert_eq!(row(Security::EnhancedOpen).password(supplied).unwrap(), None);
    }
}

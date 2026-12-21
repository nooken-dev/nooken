//! `BlueZ` on the default controller. All commands run in a background job.
use serde_json::{Value, json};

use std::{
    collections::{BTreeMap, BTreeSet},
    time::Duration,
};

/// Controller client used for power, discovery and device operations.
const CTL: &str = "/usr/bin/bluetoothctl";
/// Radio switch client used to lift a software block during explicit power-on.
const RFKILL: &str = "/usr/bin/rfkill";
/// Deadline for controller and device list queries.
const SHORT: Duration = Duration::from_secs(3);
/// Error when the requested radio state cannot be reached or confirmed.
const POWER_FAILED: &str = "Could not change Bluetooth power. Check the radio switch and system permissions.";
/// Error when the incoming selection no longer matches the current device state.
const REFRESH: &str = "This device changed. Scan again and select it.";
/// Status message when the default controller cannot be queried.
const UNAVAILABLE: &str = "Bluetooth is unavailable. Check the adapter, Bluetooth service and bluez-utils.";
/// Error when the system service cannot establish or confirm a bond.
const PAIR_FAILED: &str =
    "Pairing failed. Put the device in pairing mode and scan again. For a PIN or confirmation, pair in system Bluetooth settings.";
/// Error when the controller cannot start a discovery session.
const SCAN_FAILED: &str = "Bluetooth discovery could not start. Check the adapter and try again.";
/// A bounded system command supplied by the bridge or a test transport.
type Command<'transport> = &'transport dyn Fn(&str, &[&str], Option<&[u8]>, Duration) -> Result<String, String>;

/// The actions offered for the default Bluetooth controller.
enum Request {
    /// Read the current power and device state.
    Status,
    /// Start a discovery session and report devices seen nearby.
    Scan,
    /// Change the controller's power state.
    Power {
        /// Whether the controller should be powered on.
        enabled: bool,
    },
    /// Change the selected device's bond or connection state.
    Device {
        /// Mutation requested by the game.
        action: DeviceAction,
        /// Canonical `BlueZ` address of the selected device.
        address: DeviceAddress,
    },
}

impl Request {
    /// Decodes and validates a Godot request before starting any `BlueZ` commands.
    ///
    /// # Errors
    /// Returns the existing wire error for an unknown action, invalid address or missing power state.
    fn parse(arguments: &Value) -> Result<Self, String> {
        let device = |action| {

            let address = arguments["id"].as_str().and_then(DeviceAddress::parse).ok_or(REFRESH)?;

            Ok(Self::Device { action, address })

        };

        match arguments["action"].as_str() {
            Some("status") => Ok(Self::Status),
            Some("scan") => Ok(Self::Scan),

            Some("power") => Ok(Self::Power {
                enabled: arguments["enabled"].as_bool().ok_or("Choose a Bluetooth power state.")?,
            }),

            Some("pair") => device(DeviceAction::Pair),
            Some("connect") => device(DeviceAction::Connect),
            Some("disconnect") => device(DeviceAction::Disconnect),
            Some("forget") => device(DeviceAction::Forget),
            _ => Err("Unknown Bluetooth action.".into()),
        }
    }
}

/// An address validated for use in a `BlueZ` command and normalized for comparisons.
#[derive(Clone, PartialEq, Eq, PartialOrd, Ord)]
struct DeviceAddress(String);

impl DeviceAddress {
    /// Accepts six hexadecimal octets and keeps the uppercase form used in game replies.
    fn parse(value: &str) -> Option<Self> {
        (value.len() == 17
            && value
                .bytes()
                .enumerate()
                .all(|(index, byte)| if index % 3 == 2 { byte == b':' } else { byte.is_ascii_hexdigit() }))
        .then(|| Self(value.to_ascii_uppercase()))
    }
}

/// A mutation that `BlueZ` can apply to one selected device.
#[derive(Clone, Copy)]
enum DeviceAction {
    /// Form a new bond with a nearby device.
    Pair,
    /// Connect a paired device.
    Connect,
    /// End the device's current connection.
    Disconnect,
    /// Remove a stored bond and any active connection.
    Forget,
}

/// The command and error used for one permitted device mutation.
struct DeviceCommand {
    /// Verb accepted by bluetoothctl.
    verb: &'static str,
    /// Maximum total time the transport will wait.
    timeout: Duration,
    /// Public error when the operation or its confirmation fails.
    failure: &'static str,
}

impl DeviceAction {
    /// Returns the `BlueZ` verb, bounded wait time and public failure for this action.
    fn command(self) -> DeviceCommand {
        let (verb, seconds, failure) = match self {
            Self::Pair => ("pair", 20, PAIR_FAILED),
            Self::Connect => ("connect", 15, "Could not connect. Wake the device and try again."),
            Self::Disconnect => ("disconnect", 8, "Could not disconnect this device."),
            Self::Forget => ("remove", 8, "Could not forget this device."),
        };

        DeviceCommand {
            verb,
            timeout: Duration::from_secs(seconds),
            failure,
        }
    }

    /// Checks the current device state, performs one mutation and returns a verified new snapshot.
    ///
    /// # Errors
    /// Returns an error if the device changed, `BlueZ` fails, or a fresh snapshot cannot confirm the requested action.
    fn apply(self, address: &DeviceAddress, before: &Devices, command: Command<'_>) -> Result<Devices, String> {
        let paired = before.paired.contains_key(address);
        let connected = before.connected.contains_key(address);

        let allowed = match self {
            // Keep authentication with the desktop's BlueZ agent. An existing bond is never paired again.
            Self::Pair => !paired && listed_devices(command, &["devices"])?.contains_key(address),
            Self::Connect => paired && !connected,
            Self::Disconnect => connected,
            Self::Forget => paired,
        };

        if !allowed {
            return Err(REFRESH.into());
        }

        let details = self.command();
        let output = command(CTL, &[details.verb, &address.0], None, details.timeout).map_err(|_| details.failure)?;
        let after = Devices::read(command)?;

        let confirmed = match self {
            // A private LE address can resolve to a different identity when
            // pairing. Require both BlueZ success and a new bond in that case.
            Self::Pair => {
                after.paired.contains_key(address)
                    || (output.lines().any(|line| line.trim() == "Pairing successful")
                        && after.paired.keys().any(|address| !before.paired.contains_key(address)))
            }

            Self::Connect => after.connected.contains_key(address),
            Self::Disconnect => !after.connected.contains_key(address),
            Self::Forget => !after.paired.contains_key(address) && !after.connected.contains_key(address),
        };

        if !confirmed {
            return Err(details.failure.into());
        }

        Ok(after)
    }
}

/// The default controller's paired and connected lists at one point in the job.
struct Devices {
    /// The names of paired devices by address.
    paired: BTreeMap<DeviceAddress, String>,
    /// The names of connected devices by address.
    connected: BTreeMap<DeviceAddress, String>,
}

impl Devices {
    /// Reads the paired list followed by the connected list from `BlueZ`.
    ///
    /// # Errors
    /// Propagates a failure to query either list.
    fn read(command: Command<'_>) -> Result<Self, String> {
        Ok(Self {
            paired: listed_devices(command, &["devices", "Paired"])?,
            connected: listed_devices(command, &["devices", "Connected"])?,
        })
    }

    /// Combines the current device lists with names for devices seen in this scan.
    ///
    /// # Errors
    /// Propagates a failure to request names for nearby devices.
    fn rows(&self, nearby: &BTreeSet<DeviceAddress>, command: Command<'_>) -> Result<Vec<Value>, String> {
        let mut names = self.paired.clone();

        names.extend(self.connected.clone());

        if !nearby.is_empty() {
            names.extend(
                listed_devices(command, &["devices"])?
                    .into_iter()
                    .filter(|(address, _)| nearby.contains(address)),
            );
        }

        Ok(names
            .into_iter()
            .map(|(address, name)| {

                let paired = self.paired.contains_key(&address);
                let connected = self.connected.contains_key(&address);
                let nearby = nearby.contains(&address);

                json!({"id":address.0, "name":name, "paired":paired, "connected":connected, "nearby":nearby})

            })
            .collect())
    }
}

/// Runs one validated Bluetooth job through the host's command transport.
///
/// # Errors
/// Returns a request, discovery, power or device mutation error suitable for the game.
pub(crate) fn run(arguments: &Value) -> Result<Value, String> {
    execute(arguments, &crate::wireless::command)
}

/// Reads power from the default controller, or returns `None` when `BlueZ` reports no usable controller.
fn power(command: Command<'_>) -> Option<bool> {
    let output = command(CTL, &["show"], None, SHORT).ok()?;

    output.lines().find_map(|line| match line.trim() {
        "Powered: yes" => Some(true),
        "Powered: no" => Some(false),
        _ => None,
    })
}

/// Lifts a software block only when rfkill identifies one unambiguous Bluetooth controller.
///
/// # Errors
/// Returns an error if the controller cannot be identified or rfkill fails.
fn unblock(command: Command<'_>) -> Result<(), String> {
    let switches = command(
        RFKILL,
        &["--raw", "--noheadings", "--output", "ID,DEVICE,SOFT,HARD", "list", "bluetooth"],
        None,
        SHORT,
    )?;

    let mut controllers = switches.lines().filter_map(|line| {

        let mut fields = line.split_whitespace();
        let identifier = fields.next()?.parse::<u32>().ok()?;

        fields.next()?.strip_prefix("hci")?.parse::<u32>().ok()?;
        Some((identifier, fields.next()?, fields.next()?))

    });

    let (Some((identifier, "blocked", "unblocked")), None) = (controllers.next(), controllers.next()) else {
        return Err(POWER_FAILED.into());
    };

    command(RFKILL, &["unblock", &identifier.to_string()], None, SHORT)?;
    Ok(())
}

/// Sets and verifies the requested power state. An explicit power-on may lift a controller software block.
///
/// # Errors
/// Reports a power failure when `BlueZ` or rfkill rejects the change or the controller does not confirm it.
fn set_power(command: Command<'_>, enabled: bool) -> Result<(), String> {
    let state = if enabled { "on" } else { "off" };
    let change = || command(CTL, &["power", state], None, Duration::from_secs(5));

    if change().is_err() {

        if !enabled {
            return Err(POWER_FAILED.into());
        }

        unblock(command).map_err(|_| POWER_FAILED)?;

        // BlueZ AutoEnable may power up the adapter on unblock.
        if power(command) == Some(true) {
            return Ok(());
        }

        change().map_err(|_| POWER_FAILED)?;

    }

    if power(command) != Some(enabled) {
        return Err(POWER_FAILED.into());
    }

    Ok(())
}

/// Dispatches a decoded request and publishes observed controller and device status.
///
/// # Errors
/// Propagates invalid requests and failures while changing power, discovering or controlling devices.
fn execute(arguments: &Value, command: Command<'_>) -> Result<Value, String> {
    let request = Request::parse(arguments)?;
    let unavailable = || json!({"available":false, "powered":false, "devices":[], "message":UNAVAILABLE});

    let Some(mut powered) = power(command) else {
        return Ok(unavailable());
    };

    if let Request::Power { enabled } = request
        && enabled != powered
    {

        set_power(command, enabled)?;
        powered = enabled;

    }

    if !powered {
        return Ok(json!({"available":true, "powered":false, "devices":[], "message":"Bluetooth is turned off."}));
    }

    let nearby = if matches!(request, Request::Scan) {

        // Keep the client alive for discovery. Its exit releases only its
        // own BlueZ session, leaving other clients' scans alone.
        let output = command(CTL, &["--timeout", "6", "scan", "on"], None, Duration::from_secs(9)).map_err(|_| SCAN_FAILED)?;

        sightings(&output)?

    } else {
        BTreeSet::new()
    };

    let initial = Devices::read(command)?;

    let devices = if let Request::Device { action, ref address } = request {
        action.apply(address, &initial, command)?
    } else {
        initial
    };

    if matches!(request, Request::Scan | Request::Device { .. }) {
        match power(command) {
            None => return Ok(unavailable()),
            Some(false) => return Ok(json!({"available":true,"powered":false,"devices":[]})),
            Some(true) => (),
        }
    }

    let rows = devices.rows(&nearby, command)?;

    Ok(json!({"available":true,"powered":true,"devices":rows}))
}

/// Queries one `BlueZ` device list and normalizes the returned addresses.
///
/// # Errors
/// Propagates the error if the list command cannot complete.
fn listed_devices(command: Command<'_>, arguments: &[&str]) -> Result<BTreeMap<DeviceAddress, String>, String> {
    command(CTL, arguments, None, SHORT).map(|output| listed(&output))
}

/// Reads valid addresses and bounded aliases from `BlueZ`'s `devices` output.
fn listed(output: &str) -> BTreeMap<DeviceAddress, String> {
    output
        .lines()
        .filter_map(|line| {

            let device = line.strip_prefix("Device ")?;
            let (address, alias) = device.split_once(' ').unwrap_or((device, ""));
            let address = DeviceAddress::parse(address)?;
            let mut name: String = alias.trim().chars().filter(|character| !character.is_control()).take(128).collect();

            if name.is_empty() {
                name.clone_from(&address.0);
            }

            Some((address, name))

        })
        .collect()
}

/// Uses fresh `BlueZ` discovery objects and signal reports to find nearby devices.
///
/// # Errors
/// Returns a discovery error if `BlueZ` never acknowledged the request, even when the process exited successfully.
fn sightings(output: &str) -> Result<BTreeSet<DeviceAddress>, String> {
    let mut lines = output.lines();

    if !lines.any(|line| line.trim() == "Discovery started") {
        // With --timeout even a failed StartDiscovery may exit successfully.
        return Err(SCAN_FAILED.into());
    }

    let mut seen = BTreeSet::new();

    for line in lines {

        // Only the event tag contains BlueZ's optional ANSI colour sequences.
        let Some((tag, device)) = line.trim().strip_prefix('[').and_then(|line| line.split_once("] Device ")) else {
            continue;
        };

        let (address, detail) = device.split_once(' ').unwrap_or((device, ""));
        let Some(address) = DeviceAddress::parse(address) else { continue };

        if tag.contains("DEL") {
            seen.remove(&address);
        } else if tag.contains("NEW") || (tag.contains("CHG") && detail.starts_with("RSSI: ") && !detail.ends_with("nil")) {
            seen.insert(address);
        }

    }

    Ok(seen)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;

    const ON: &str = "Controller 00:11:22:33:44:55\n\tPowered: yes\n";
    const OFF: &str = "Controller 00:11:22:33:44:55\n\tPowered: no\n";
    const ID: &str = "AA:BB:CC:DD:EE:FF";
    const DEVICE: &str = "Device AA:BB:CC:DD:EE:FF Headphones 🎧\n";

    #[test]
    fn validates_actions_before_calling_bluez() {
        for args in [
            json!({"action":"power","enabled":"off"}),
            json!({"action":"trust","id":ID}),
            json!({"action":"pair","id":"AA:BB:CC:DD:EE:FF\nquit"}),
            json!({"action":"connect","id":"--help"}),
            json!({"action":"disconnect","id":"AA-BB-CC-DD-EE-FF"}),
            json!({"action":"forget","id":"*"}),
        ] {
            assert!(execute(&args, &|_, _, _, _| panic!("invalid request")).is_err());
        }
    }

    #[test]
    fn distinguishes_missing_service_or_controller_from_power_off() {
        for output in [Err("missing".into()), Ok("No default controller available".into()), Ok(OFF.into())] {

            let result = execute(&json!({"action":"status"}), &|_, args, _, _| {

                assert_eq!(args, ["show"]);

                output.clone()

            })
            .unwrap();

            assert_eq!(result["available"], output.as_deref() == Ok(OFF));
            assert_eq!(result["powered"], false);
            assert_eq!(result["devices"], json!([]));

            assert!(result["message"].is_string());

        }
    }

    #[test]
    fn paired_device_cannot_be_paired_again() {
        let result = execute(&json!({"action":"pair", "id":ID}), &|program, arguments, _, _| {

            assert_eq!(program, CTL);

            match arguments {
                ["show"] => Ok(ON.into()),
                ["devices", "Paired"] => Ok(DEVICE.into()),
                ["devices", "Connected"] => Ok(String::new()),
                _ => panic!("already paired device must neither be searched for nor paired again"),
            }

        });

        assert_eq!(result.unwrap_err(), REFRESH);
    }

    #[test]
    fn explicit_power_on_can_lift_an_unambiguous_software_block() {
        let enabled = Cell::new(false);

        let reply = execute(&json!({"action":"power","enabled":true}), &|tool, args, _, _| match (tool, args) {
            (CTL, ["show"]) => Ok(if enabled.get() { ON } else { OFF }.into()),
            (CTL, ["power", "on"]) => Err("blocked".into()),
            (RFKILL, [.., "list", "bluetooth"]) => Ok("2 platform_bt unblocked unblocked\n17 hci0 blocked unblocked\n".into()),

            (RFKILL, ["unblock", "17"]) => {

                enabled.set(true);
                Ok(String::new())

            }

            (CTL, ["devices", _]) => Ok(String::new()),
            _ => panic!("unexpected command {tool} {args:?}"),
        })
        .unwrap();

        assert_eq!(reply["powered"], true);

        for switches in [
            "17 hci0 blocked blocked",
            "17 hci0 unblocked unblocked",
            "17 hci0 blocked unblocked\n18 hci1 blocked unblocked",
        ] {
            assert!(
                unblock(&|tool, args, _, _| {
                    assert_eq!(tool, RFKILL);
                    assert!(matches!(args, [.., "list", "bluetooth"]));
                    Ok(switches.into())
                })
                .is_err()
            );
        }
    }

    #[test]
    fn scan_joins_current_names_and_state_without_listing_stale_devices() {
        let output = "[NEW] Device 01:02:03:04:05:06 Cached\n\
            Discovery started\n\
            [\x1b[0;92mNEW\x1b[0m] Device aa:bb:cc:dd:ee:ff Unknown\n\
            [CHG] Device 11:22:33:44:55:66 RSSI: 0xffffffce (-50)\n\
            [NEW] Device 21:22:33:44:55:66 Removed\n\
            [DEL] Device 21:22:33:44:55:66 Removed\n";

        assert!(sightings("Failed to start discovery: org.bluez.Error.Failed").is_err());

        let result = execute(&json!({"action":"scan"}), &|program, args, stdin, limit| {

            assert_eq!(program, CTL);
            assert_eq!(stdin, None);

            assert!(limit <= Duration::from_secs(9));

            Ok(match args {
                ["show"] => ON.into(),
                ["--timeout", "6", "scan", "on"] => output.into(),
                ["devices", "Paired"] => "Device 10:22:33:44:55:66 Keys\n".into(),
                ["devices", "Connected"] => "Device 11:22:33:44:55:66 Mouse\n".into(),
                ["devices"] => format!("{DEVICE}Device 01:02:03:04:05:06 Cached\nDevice 21:22:33:44:55:66 Removed\n"),
                _ => panic!("unexpected command {args:?}"),
            })

        })
        .unwrap();

        assert_eq!(
            result["devices"],
            json!([
                {"id":"10:22:33:44:55:66","name":"Keys","paired":true,"connected":false,"nearby":false},
                {"id":"11:22:33:44:55:66","name":"Mouse","paired":false,"connected":true,"nearby":true},
                {"id":ID,"name":"Headphones 🎧","paired":false,"connected":false,"nearby":true}
            ])
        );
    }

    #[test]
    fn device_actions_report_fresh_state_without_automatic_trust_or_pin() {
        let paired = Cell::new(false);
        let connected = Cell::new(false);

        let request = |action| {
            execute(
                &json!({"action":action, "id":ID.to_ascii_lowercase()}),
                &|program, args, stdin, limit| {

                    assert_eq!(program, CTL);
                    assert_eq!(stdin, None);

                    assert!(limit <= Duration::from_secs(20));

                    match args {
                        ["show"] => return Ok(ON.into()),
                        ["devices"] => return Ok(DEVICE.into()),

                        ["devices", "Paired"] => {
                            return Ok(if paired.get() { DEVICE } else { "" }.into());
                        }

                        ["devices", "Connected"] => {
                            return Ok(if connected.get() { DEVICE } else { "" }.into());
                        }

                        ["pair", ID] => paired.set(true),
                        ["connect", ID] => connected.set(true),
                        ["disconnect", ID] => connected.set(false),
                        ["remove", ID] => paired.set(false),
                        _ => panic!("unexpected command {args:?}"),
                    }

                    Ok(String::new())

                },
            )
            .unwrap()["devices"]
                .take()
        };

        assert_eq!(request("pair")[0]["paired"], true);
        assert_eq!(request("connect")[0]["connected"], true);
        assert_eq!(request("disconnect")[0]["connected"], false);
        assert_eq!(request("forget"), json!([]));
    }

    #[test]
    fn pairing_errors_and_unchanged_state_give_pin_guidance() {
        for result in [Err("rejected".into()), Ok(String::new())] {

            let error = execute(&json!({"action":"pair", "id":ID}), &|_, args, stdin, _| {

                assert_eq!(stdin, None);

                match args {
                    ["show"] => Ok(ON.into()),
                    ["devices"] => Ok(DEVICE.into()),
                    ["devices", _] => Ok(String::new()),
                    ["pair", ID] => result.clone(),
                    _ => panic!("unexpected command {args:?}"),
                }

            })
            .unwrap_err();

            assert!(error.contains("PIN"));

        }
    }
}

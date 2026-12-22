//! `BlueZ` on the default controller. All commands run in a background job.
//!
//! A small helper on the system bus registers Puffin Bay as the default
//! `org.bluez.Agent1`. It answers only for the device the player chose to pair,
//! and every code or PIN is shown or typed in the game.
use serde_json::{Value, json};

use std::{
    collections::{BTreeMap, BTreeSet},
    io::{self, BufRead, BufReader, Read, Write},
    os::{fd::OwnedFd, unix::net::UnixStream},
    process::{Child, Stdio},
    sync::Mutex,
    time::{Duration, Instant},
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
const PAIR_FAILED: &str = "Pairing failed. Put the device in pairing mode, scan again and try once more.";
/// Error when the device refused the code or PIN, or the codes did not match.
const PAIR_CODE: &str = "The device did not accept the code. Put it in pairing mode and try again.";
/// Status when the player cancelled a pairing request in the game.
const PAIR_DECLINED: &str = "Pairing cancelled. The device was not paired.";
/// Error when the pairing helper cannot reach `BlueZ` on the system bus.
const AGENT_OFFLINE: &str = "The Bluetooth pairing service is unavailable. Check the Bluetooth service and Python GObject.";
/// Longest wait for a pairing to finish, including time to read or type a code.
const PAIR_WAIT: Duration = Duration::from_secs(100);
/// Interval between pairing status checks while a code may be on screen.
const PAIR_POLL: Duration = Duration::from_millis(150);
/// Error when the controller cannot start a discovery session.
const SCAN_FAILED: &str = "Bluetooth discovery could not start. Check the adapter and try again.";
/// A bounded system command supplied by the bridge or a test transport.
type Command<'transport> = &'transport dyn Fn(&str, &[&str], Option<&[u8]>, Duration) -> Result<String, String>;
/// The running job, which shows pairing prompts and can be cancelled.
type Progress<'job> = &'job dyn Report;

/// What a Bluetooth job needs from the worker that runs it.
pub(crate) trait Report {
    /// Publishes a pairing prompt, or its removal, while the job is still running.
    fn progress(&self, data: Value);
    /// Whether the game is shutting down or no longer wants the result.
    fn cancelled(&self) -> bool;
}

impl Report for crate::jobs::Context {
    fn progress(&self, data: Value) {
        Self::progress(self, data);
    }

    fn cancelled(&self) -> bool {
        Self::cancelled(self)
    }
}

/// The pairing agent as seen by a Bluetooth job. Tests supply a fake.
pub(crate) trait Agent {
    /// Sends one request to the agent and returns its reply.
    ///
    /// # Errors
    /// Returns the agent's own error, or an unavailable error when it cannot be reached.
    fn exchange(&self, request: &Value) -> Result<Value, String>;
}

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
    /// Answer the pairing prompt the game is showing.
    Answer {
        /// Serial of the prompt being answered.
        request: u64,
        /// Whether the player confirmed the prompt.
        accept: bool,
        /// The PIN or passkey the player typed, if the prompt asked for one.
        code: Option<String>,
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

            Some("answer") => {

                let code = match &arguments["code"] {
                    Value::Null => None,
                    Value::String(code) if (1..=16).contains(&code.len()) => Some(code.clone()),
                    _ => return Err("Enter the code shown on or supplied with the device.".into()),
                };

                Ok(Self::Answer {
                    request: arguments["request"].as_u64().ok_or("This pairing request has already closed.")?,
                    accept: arguments["accept"].as_bool().ok_or("Choose whether to pair.")?,
                    code,
                })

            }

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

impl DeviceAddress {
    /// Whether a listed name is only `BlueZ`'s address fallback.
    fn placeholder(&self, name: &str) -> bool {
        name.is_empty() || name.eq_ignore_ascii_case(&self.0) || name.eq_ignore_ascii_case(&self.0.replace(':', "-"))
    }
}

/// Names a device that sent no alias, from a late `BlueZ` name or its type.
/// The flag says whether the device itself supplied the name.
fn describe(details: &Value) -> (String, bool) {
    let name: String = details["name"]
        .as_str()
        .unwrap_or("")
        .trim()
        .chars()
        .filter(|character| !character.is_control())
        .take(128)
        .collect();

    if !name.is_empty() && !name.bytes().all(|byte| byte.is_ascii_hexdigit() || byte == b'-' || byte == b':') {
        return (name, true);
    }

    let kind = match details["icon"].as_str().unwrap_or("") {
        "audio-headset" | "audio-headphones" => "Unnamed headphones",
        "audio-card" => "Unnamed audio device",
        "input-keyboard" => "Unnamed keyboard",
        "input-mouse" => "Unnamed mouse",
        "input-gaming" => "Unnamed game controller",
        "input-tablet" => "Unnamed drawing tablet",
        "phone" => "Unnamed phone",
        "computer" => "Unnamed computer",
        _ => "Unnamed device",
    };

    (kind.into(), false)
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
    fn apply(
        self,
        address: &DeviceAddress,
        before: &Devices,
        command: Command<'_>,
        agent: &dyn Agent,
        progress: Progress<'_>,
    ) -> Result<Devices, String> {
        let paired = before.paired.contains_key(address);
        let connected = before.connected.contains_key(address);

        let allowed = match self {
            // An existing bond is never paired again.
            Self::Pair => !paired && listed_devices(command, &["devices"])?.contains_key(address),
            Self::Connect => paired && !connected,
            Self::Disconnect => connected,
            Self::Forget => paired,
        };

        if !allowed {
            return Err(REFRESH.into());
        }

        if matches!(self, Self::Pair) {
            return pair(address, before, command, agent, progress);
        }

        let details = self.command();
        let output = command(CTL, &[details.verb, &address.0], None, details.timeout).map_err(|_| details.failure)?;
        let after = Devices::read(command)?;

        let confirmed = match self {
            Self::Pair => bonded(address, before, &after, &output).is_some(),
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

/// Finds the new bond for a pairing. A private LE address can resolve to a
/// different identity when pairing, so then require both `BlueZ` success and a new bond.
fn bonded(address: &DeviceAddress, before: &Devices, after: &Devices, output: &str) -> Option<DeviceAddress> {
    if after.paired.contains_key(address) {
        return Some(address.clone());
    }

    if !output.lines().any(|line| line.trim() == "Pairing successful") {
        return None;
    }

    after.paired.keys().find(|address| !before.paired.contains_key(*address)).cloned()
}

/// Pairs through the game's agent, then trusts and connects the new bond so it
/// reconnects later and audio devices offer their sound profiles.
///
/// # Errors
/// Returns a cancelled, rejected-code or failed pairing error.
fn pair(
    address: &DeviceAddress,
    before: &Devices,
    command: Command<'_>,
    agent: &dyn Agent,
    progress: Progress<'_>,
) -> Result<Devices, String> {
    let output = match agent.exchange(&json!({"action":"pair", "id":address.0})) {
        Ok(_) => {

            let outcome = follow(agent, progress);

            let _ = agent.exchange(&json!({"action":"disarm"}));

            progress.progress(json!({"prompt":null}));

            match outcome.as_deref() {
                Some("paired") => "Pairing successful".to_owned(),
                Some("declined") => return Err(PAIR_DECLINED.into()),
                Some("rejected") => return Err(PAIR_CODE.into()),
                _ => return Err(PAIR_FAILED.into()),
            }

        }

        // Without the helper, devices that need no code can still pair.
        Err(_) => command(CTL, &["pair", &address.0], None, Duration::from_secs(20)).map_err(|_| PAIR_FAILED)?,
    };

    let after = Devices::read(command)?;
    let bond = bonded(address, before, &after, &output).ok_or(PAIR_FAILED)?;

    // A trusted device may reconnect and use its profiles without a prompt.
    let _ = command(CTL, &["trust", &bond.0], None, SHORT);

    if !after.connected.contains_key(&bond) {
        // Some accessories need a moment after bonding. A failure keeps the bond.
        let _ = command(CTL, &["connect", &bond.0], None, Duration::from_secs(15));
    }

    Devices::read(command)
}

/// Reports each prompt change to the game until `BlueZ` finishes the pairing.
/// Returns `paired`, `declined`, `rejected` or `failed`, or `None` on timeout.
fn follow(agent: &dyn Agent, progress: Progress<'_>) -> Option<String> {
    let start = Instant::now();
    let mut shown = Value::Null;

    while start.elapsed() < PAIR_WAIT && !progress.cancelled() {

        let Ok(status) = agent.exchange(&json!({"action":"status"})) else {
            return None;
        };

        if let Some(outcome) = status["outcome"].as_str() {

            let rejected = matches!(status["reason"].as_str(), Some("AuthenticationFailed" | "AuthenticationRejected"));

            return Some(if outcome == "failed" && rejected { "rejected" } else { outcome }.to_owned());

        }

        let prompt = status["prompt"].clone();

        if prompt != shown {

            progress.progress(json!({"prompt":prompt}));
            shown = prompt;

        }

        std::thread::sleep(PAIR_POLL);

    }

    None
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
    fn rows(&self, nearby: &BTreeSet<DeviceAddress>, command: Command<'_>, agent: &dyn Agent) -> Result<Vec<Value>, String> {
        let mut names = self.paired.clone();

        names.extend(self.connected.clone());

        if !nearby.is_empty() {
            names.extend(
                listed_devices(command, &["devices"])?
                    .into_iter()
                    .filter(|(address, _)| nearby.contains(address)),
            );
        }

        // BlueZ uses the address as the alias of a device that sent no name.
        // Ask the agent for a late name or the device type only when needed.
        let details = if names.iter().any(|(address, name)| address.placeholder(name)) {
            agent.exchange(&json!({"action":"names"})).unwrap_or_default()
        } else {
            Value::Null
        };

        Ok(names
            .into_iter()
            .map(|(address, mut name)| {

                let paired = self.paired.contains_key(&address);
                let connected = self.connected.contains_key(&address);
                let nearby = nearby.contains(&address);
                let mut named = !address.placeholder(&name);

                if !named {
                    (name, named) = describe(&details["devices"][&address.0]);
                }

                json!({"id":address.0, "name":name, "named":named, "paired":paired, "connected":connected, "nearby":nearby})

            })
            .collect())
    }
}

/// Runs one validated Bluetooth job through the host's command transport.
///
/// # Errors
/// Returns a request, discovery, power or device mutation error suitable for the game.
pub(crate) fn run(arguments: &Value, progress: Progress<'_>) -> Result<Value, String> {
    execute(arguments, &crate::wireless::command, &System, progress)
}

/// The helper process started on first use and kept for the game's lifetime.
static HELPER: Mutex<Option<Helper>> = Mutex::new(None);

/// The production agent: one helper on the system bus, shared by all jobs.
struct System;

impl Agent for System {
    fn exchange(&self, request: &Value) -> Result<Value, String> {
        let mut helper = HELPER.lock().map_err(|_| AGENT_OFFLINE)?;

        if helper.is_none() {
            *helper = Some(Helper::start().map_err(|_| AGENT_OFFLINE)?);
        }

        match helper.as_mut().map(|helper| helper.exchange(request)) {
            Some(Ok(reply)) => match reply["error"].as_str() {
                Some(error) => Err(error.into()),
                None => Ok(reply),
            },

            _ => {

                *helper = None;
                Err(AGENT_OFFLINE.into())

            }
        }
    }
}

/// Unregisters the agent by closing its helper when the game shuts down.
pub(crate) fn shutdown() {
    if let Ok(mut helper) = HELPER.lock() {
        *helper = None;
    }
}

/// The agent helper and the socket on its standard input.
struct Helper {
    /// Python helper holding the agent's system bus connection.
    child: Child,
    /// Full-duplex request socket on the helper's fd 0.
    socket: UnixStream,
}

impl Helper {
    /// Starts the helper with a private socket. Its exit unregisters the agent.
    fn start() -> io::Result<Self> {
        let (socket, peer) = UnixStream::pair()?;
        let timeout = Some(Duration::from_secs(5));

        socket.set_read_timeout(timeout)?;
        socket.set_write_timeout(timeout)?;

        let child = std::process::Command::new("/usr/bin/python3")
            .args(["-I", "-B", "-c", include_str!("../scripts/desktop/bluetooth_agent.py")])
            .env_remove("G_DBUS_DEBUG")
            .env("GIO_USE_VFS", "local")
            .stdin(OwnedFd::from(peer))
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()?;

        Ok(Self { child, socket })
    }

    /// Sends one JSON line and reads one bounded JSON line back.
    fn exchange(&mut self, request: &Value) -> io::Result<Value> {
        let mut line = serde_json::to_vec(request)?;

        line.push(b'\n');
        self.socket.write_all(&line)?;
        line.clear();
        BufReader::new(&self.socket).take(1024 * 1024).read_until(b'\n', &mut line)?;

        if !line.ends_with(b"\n") {
            return Err(io::ErrorKind::InvalidData.into());
        }

        Ok(serde_json::from_slice(&line)?)
    }
}

impl Drop for Helper {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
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
fn execute(arguments: &Value, command: Command<'_>, agent: &dyn Agent, progress: Progress<'_>) -> Result<Value, String> {
    let request = Request::parse(arguments)?;

    // An answer goes only to the agent. It never starts another BlueZ command.
    if let Request::Answer { request, accept, code } = request {

        agent.exchange(&json!({"action":"answer", "request":request, "accept":accept, "code":code}))?;

        return Ok(json!({"ok":true}));

    }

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

    // Register the agent as soon as the page reads the radio, so a pairing
    // never starts without it. A missing helper only limits pairing.
    let _ = agent.exchange(&json!({"action":"status"}));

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
        action.apply(address, &initial, command, agent, progress)?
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

    let rows = devices.rows(&nearby, command, agent)?;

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
    use std::{cell::Cell, collections::VecDeque};

    /// A machine without the helper: pairing falls back to bluetoothctl alone.
    struct NoAgent;

    impl Agent for NoAgent {
        fn exchange(&self, _: &Value) -> Result<Value, String> {
            Err(AGENT_OFFLINE.into())
        }
    }

    /// A scripted agent that records every request and replays status replies.
    #[derive(Default)]
    struct FakeAgent {
        requests: Mutex<Vec<Value>>,
        statuses: Mutex<VecDeque<Value>>,
        names: Value,
    }

    impl FakeAgent {
        fn scripted(statuses: impl IntoIterator<Item = Value>) -> Self {
            Self {
                statuses: Mutex::new(statuses.into_iter().collect()),
                ..Self::default()
            }
        }

        fn actions(&self) -> Vec<String> {
            self.requests
                .lock()
                .unwrap()
                .iter()
                .map(|request| request["action"].as_str().unwrap().to_owned())
                .collect()
        }
    }

    impl Agent for FakeAgent {
        fn exchange(&self, request: &Value) -> Result<Value, String> {
            self.requests.lock().unwrap().push(request.clone());

            Ok(match request["action"].as_str() {
                Some("status") => self.statuses.lock().unwrap().pop_front().unwrap_or_else(|| json!({"agent":true})),
                Some("names") => self.names.clone(),
                _ => json!({"ok":true}),
            })
        }
    }

    /// Records the prompts a job would show in the game.
    #[derive(Default)]
    struct Screen(Mutex<Vec<Value>>);

    impl Report for Screen {
        fn progress(&self, data: Value) {
            self.0.lock().unwrap().push(data);
        }

        fn cancelled(&self) -> bool {
            false
        }
    }

    fn plain(arguments: &Value, command: Command<'_>) -> Result<Value, String> {
        execute(arguments, command, &NoAgent, &Screen::default())
    }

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
            assert!(plain(&args, &|_, _, _, _| panic!("invalid request")).is_err());
        }
    }

    #[test]
    fn distinguishes_missing_service_or_controller_from_power_off() {
        for output in [Err("missing".into()), Ok("No default controller available".into()), Ok(OFF.into())] {

            let result = plain(&json!({"action":"status"}), &|_, args, _, _| {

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
        let result = plain(&json!({"action":"pair", "id":ID}), &|program, arguments, _, _| {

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

        let reply = plain(&json!({"action":"power","enabled":true}), &|tool, args, _, _| match (tool, args) {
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

        let result = plain(&json!({"action":"scan"}), &|program, args, stdin, limit| {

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
                {"id":"10:22:33:44:55:66","name":"Keys","named":true,"paired":true,"connected":false,"nearby":false},
                {"id":"11:22:33:44:55:66","name":"Mouse","named":true,"paired":false,"connected":true,"nearby":true},
                {"id":ID,"name":"Headphones 🎧","named":true,"paired":false,"connected":false,"nearby":true}
            ])
        );
    }

    #[test]
    fn device_actions_report_fresh_state_and_trust_new_bonds() {
        let paired = Cell::new(false);
        let connected = Cell::new(false);

        let request = |action| {
            plain(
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
                        ["trust", ID] => assert!(paired.get(), "trust only a new bond"),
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
        assert_eq!(request("disconnect")[0]["connected"], false);
        assert_eq!(request("connect")[0]["connected"], true);
        assert_eq!(request("disconnect")[0]["connected"], false);
        assert_eq!(request("forget"), json!([]));
    }

    #[test]
    fn pairing_errors_and_unchanged_state_never_point_to_system_settings() {
        for result in [Err("rejected".into()), Ok(String::new())] {

            let error = plain(&json!({"action":"pair", "id":ID}), &|_, args, stdin, _| {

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

            assert_eq!(error, PAIR_FAILED);

            assert!(!error.contains("system"));

        }
    }

    /// Commands for a device that is nearby, not yet paired, and bonds on request.
    fn bonding(
        paired: &Cell<bool>,
        connected: &Cell<bool>,
        log: &Mutex<Vec<String>>,
    ) -> impl Fn(&str, &[&str], Option<&[u8]>, Duration) -> Result<String, String> {
        move |program, args, stdin, _| {

            assert_eq!(program, CTL);
            assert_eq!(stdin, None, "codes never reach bluetoothctl");

            log.lock().unwrap().push(args.join(" "));

            Ok(match args {
                ["show"] => ON.into(),
                ["devices"] => DEVICE.into(),
                ["devices", "Paired"] => if paired.get() { DEVICE } else { "" }.into(),
                ["devices", "Connected"] => if connected.get() { DEVICE } else { "" }.into(),
                ["trust", ID] => String::new(),

                ["connect", ID] => {

                    connected.set(true);
                    String::new()

                }

                _ => panic!("unexpected command {args:?}"),
            })

        }
    }

    #[test]
    fn pairing_shows_the_agent_code_in_the_game_then_trusts_and_connects() {
        let prompt = json!({"request":3, "kind":"confirm", "code":"012345", "id":ID});
        let paired = Cell::new(false);
        let connected = Cell::new(false);
        let log = Mutex::new(Vec::new());

        let agent = FakeAgent::scripted([
            json!({"agent":true}),
            json!({"agent":true, "prompt":null}),
            json!({"agent":true, "prompt":prompt}),
            json!({"agent":true, "prompt":prompt}),
            json!({"agent":true, "prompt":null, "outcome":"paired"}),
        ]);

        let screen = Screen::default();
        let commands = bonding(&paired, &connected, &log);

        let pair = |args: &[&str], stdin: Option<&[u8]>, limit: Duration| {

            // BlueZ records the bond while the agent reports the outcome.
            paired.set(agent.statuses.lock().unwrap().is_empty());
            commands(CTL, args, stdin, limit)

        };

        let reply = execute(
            &json!({"action":"pair", "id":ID}),
            &|_, args, stdin, limit| pair(args, stdin, limit),
            &agent,
            &screen,
        )
        .unwrap();

        assert_eq!(reply["devices"][0]["paired"], true);
        assert_eq!(reply["devices"][0]["connected"], true);
        assert_eq!(*screen.0.lock().unwrap(), [json!({"prompt":prompt}), json!({"prompt":null})]);
        assert_eq!(
            agent.actions(),
            ["status", "pair", "status", "status", "status", "status", "disarm"]
        );
        assert_eq!(agent.requests.lock().unwrap()[1], json!({"action":"pair", "id":ID}));

        let log = log.lock().unwrap();

        assert!(
            !log.iter().any(|command| command.starts_with("pair")),
            "the agent pairs, not bluetoothctl"
        );
        assert!(log.contains(&format!("trust {ID}")) && log.contains(&format!("connect {ID}")));
    }

    #[test]
    fn declined_or_rejected_pairing_explains_why_and_releases_the_agent() {
        for (status, expected) in [
            (json!({"outcome":"declined"}), PAIR_DECLINED),
            (json!({"outcome":"failed", "reason":"AuthenticationFailed"}), PAIR_CODE),
            (json!({"outcome":"failed", "reason":"AuthenticationRejected"}), PAIR_CODE),
            (json!({"outcome":"failed", "reason":"ConnectionAttemptFailed"}), PAIR_FAILED),
        ] {

            let agent = FakeAgent::scripted([json!({"agent":true}), status]);
            let screen = Screen::default();
            let paired = Cell::new(false);
            let connected = Cell::new(false);
            let log = Mutex::new(Vec::new());

            let error = execute(
                &json!({"action":"pair", "id":ID}),
                &bonding(&paired, &connected, &log),
                &agent,
                &screen,
            )
            .unwrap_err();

            assert_eq!(error, expected);
            assert_eq!(agent.actions().last().unwrap(), "disarm");
            assert_eq!(*screen.0.lock().unwrap(), [json!({"prompt":null})]);

            assert!(
                !log.lock()
                    .unwrap()
                    .iter()
                    .any(|command| command.starts_with("trust") || command.starts_with("connect"))
            );

        }
    }

    #[test]
    fn answers_go_only_to_the_agent_and_codes_are_bounded() {
        let agent = FakeAgent::default();
        let screen = Screen::default();
        let refuse = |_: &str, args: &[&str], _: Option<&[u8]>, _| -> Result<String, String> { panic!("answers never run {args:?}") };

        let reply = execute(
            &json!({"action":"answer", "request":7, "accept":true, "code":"0000"}),
            &refuse,
            &agent,
            &screen,
        )
        .unwrap();

        assert_eq!(reply, json!({"ok":true}));
        assert_eq!(
            agent.requests.lock().unwrap()[0],
            json!({"action":"answer", "request":7, "accept":true, "code":"0000"})
        );

        for invalid in [
            json!({"action":"answer", "request":7, "accept":true, "code":"12345678901234567"}),
            json!({"action":"answer", "request":7, "accept":true, "code":123_456}),
            json!({"action":"answer", "request":7, "accept":true, "code":""}),
            json!({"action":"answer", "request":-1, "accept":true}),
            json!({"action":"answer", "request":7, "accept":"yes"}),
        ] {
            assert!(execute(&invalid, &refuse, &agent, &screen).is_err());
        }

        assert_eq!(agent.requests.lock().unwrap().len(), 1);
    }

    #[test]
    fn nameless_devices_use_late_names_or_their_type_instead_of_an_address() {
        let listing = "Device 45:01:51:9B:18:AD 45-01-51-9B-18-AD
\
            Device 46:01:51:9B:18:AD 46-01-51-9B-18-AD
\
            Device 47:01:51:9B:18:AD 47-01-51-9B-18-AD
\
            Device 48:01:51:9B:18:AD Desk speaker
";

        let scan = format!(
            "Discovery started
{}",
            listing
                .lines()
                .map(|line| format!(
                    "[NEW] {line}
"
                ))
                .collect::<String>()
        );

        let command = |_: &str, args: &[&str], _: Option<&[u8]>, _| -> Result<String, String> {
            Ok(match args {
                ["show"] => ON.into(),
                ["--timeout", "6", "scan", "on"] => scan.clone(),
                ["devices"] => listing.into(),
                ["devices", _] => String::new(),
                _ => panic!("unexpected command {args:?}"),
            })
        };

        let agent = FakeAgent {
            names: json!({"devices":{
                "45:01:51:9B:18:AD":{"name":"WH-1000XM5", "icon":"audio-headset"},
                "46:01:51:9B:18:AD":{"name":"", "icon":"audio-headset"},
            }}),
            ..FakeAgent::default()
        };

        let rows = |agent: &dyn Agent| {
            execute(&json!({"action":"scan"}), &command, agent, &Screen::default()).unwrap()["devices"]
                .as_array()
                .unwrap()
                .iter()
                .map(|row| (row["name"].as_str().unwrap().to_owned(), row["named"].as_bool().unwrap()))
                .collect::<Vec<_>>()
        };

        assert_eq!(
            rows(&agent),
            [
                ("WH-1000XM5".to_owned(), true),
                ("Unnamed headphones".to_owned(), false),
                ("Unnamed device".to_owned(), false),
                ("Desk speaker".to_owned(), true),
            ]
        );

        assert!(rows(&NoAgent).iter().all(|(name, _)| !name.contains("-01-51-")));
    }
}

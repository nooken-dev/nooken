//! Linux Wi-Fi. The system service owns profiles and credentials.
//! Each reply contains available, powered, networks and an optional message.
//! A row's opaque id is resolved against a fresh snapshot before any action.
//! Only saved rows can be forgotten, including rows with in_range = false.
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    time::{Duration, Instant},
};

const SHORT: Duration = Duration::from_secs(4);
const CONNECT_TIMEOUT: Duration = Duration::from_secs(35);
const JOIN_FAILED: &str = "Could not join this Wi-Fi network. Check the password and try again.";
const POWER_FAILED: &str =
    "Could not change Wi-Fi power. Check the radio switch and system permissions.";
const NO_ADAPTER: &str = "No Wi-Fi adapter is available.";
const DISABLED: &str = "Wi-Fi is turned off.";
const REFRESH: &str = "This Wi-Fi network changed. Scan again and select it.";
const WPA: &str = "WPA";
const ENTERPRISE: &str = "802.1X";
const OPEN: &str = "Open";
const OWE: &str = "OWE";
const WEP: &str = "WEP";
const NMCLI: &str = "/usr/bin/nmcli";
type Command<'a> = &'a dyn Fn(&str, &[&str], Option<&[u8]>, Duration) -> Result<String, String>;

struct Network {
    name: String,
    security: &'static str,
    // For iwd these are the Network and KnownNetwork paths. For NetworkManager
    // these are the selected BSSID and profile UUID, never the profile name.
    target: Option<String>,
    profile: Option<String>,
    connected: bool,
    signal: u8,
}

impl Network {
    fn id(&self, device: &str) -> String {
        let key = self
            .profile
            .as_ref()
            .or(self.target.as_ref())
            .expect("network or profile");
        format!("{device}:{}:{key}:{}", self.security, self.name)
    }

    fn secure(&self) -> bool {
        !matches!(self.security, OPEN | OWE)
    }

    fn password<'a>(&self, args: &'a Value) -> Result<Option<&'a str>, String> {
        if self.target.is_none() {
            return Err("This Wi-Fi network is out of range.".into());
        }
        if !self.secure() || self.profile.is_some() {
            return Ok(None);
        }
        if self.security != WPA {
            return Err("Set up this network in your system Wi-Fi settings first.".into());
        }
        let password = args["password"]
            .as_str()
            .ok_or("Enter the Wi-Fi password.")?;
        if !((8..=63).contains(&password.len())
            || (password.len() == 64 && password.bytes().all(|b| b.is_ascii_hexdigit())))
            || password.chars().any(char::is_control)
        {
            return Err("Enter a valid Wi-Fi password.".into());
        }
        Ok(Some(password))
    }
}

fn unavailable(message: &str) -> Value {
    json!({"available":false,"powered":false,"networks":[],"message":message})
}

fn response(device: &str, mut networks: Vec<Network>) -> Value {
    networks.sort_by_key(|n| {
        (
            !n.connected,
            n.target.is_none(),
            n.profile.is_none(),
            100 - n.signal,
        )
    });
    let rows = networks
        .into_iter()
        .map(|n| {
            json!({
                "id":n.id(device), "name":n.name, "connected":n.connected,
                "saved":n.profile.is_some(), "secure":n.secure(), "security":n.security,
                "signal":n.signal, "in_range":n.target.is_some()
            })
        })
        .collect::<Vec<_>>();
    json!({"available":true,"powered":true,"networks":rows})
}

pub(crate) fn run(args: &Value) -> Result<Value, String> {
    execute(args, &crate::wireless::command)
}

fn execute(args: &Value, command: Command<'_>) -> Result<Value, String> {
    let action = args["action"].as_str().unwrap_or("");
    if !matches!(
        action,
        "status" | "scan" | "power" | "connect" | "disconnect" | "forget"
    ) {
        return Err("Unknown Wi-Fi action.".into());
    }
    let power = if action == "power" {
        Some(
            args["enabled"]
                .as_bool()
                .ok_or("Choose a Wi-Fi power state.")?,
        )
    } else {
        None
    };

    // NetworkManager can itself be using iwd. Prefer its managed Wi-Fi
    // interface, leaving standalone iwd in control of unmanaged interfaces.
    let nm = command(
        NMCLI,
        &["-t", "-f", "DEVICE,TYPE,STATE,CON-UUID", "device", "status"],
        None,
        SHORT,
    );
    let mut adapter = if let Some((device, active)) = nm.as_deref().ok().and_then(nm_device) {
        Adapter::Nm { device, active }
    } else {
        let objects = match iwd_objects(command) {
            Ok(objects) => objects,
            Err(_) if nm.is_ok() => return Ok(unavailable(NO_ADAPTER)),
            Err(_) => {
                return Ok(unavailable(
                    "Wi-Fi needs NetworkManager with nmcli or iwd with busctl.",
                ));
            }
        };
        let Some(device) = iwd_device(&objects) else {
            return Ok(unavailable(NO_ADAPTER));
        };
        Adapter::Iwd { device, objects }
    };
    if let Some(enabled) = power {
        adapter.set_power(command, enabled)?;
    }
    let (device, networks) = match &adapter {
        Adapter::Nm { device, active } => {
            let radio = command(
                NMCLI,
                &["-t", "-f", "WIFI-HW,WIFI", "general", "status"],
                None,
                SHORT,
            )?;
            let (hardware, software) = radio
                .trim()
                .split_once(':')
                .ok_or("Cannot read Wi-Fi power.")?;
            if hardware == "disabled" {
                return Ok(unavailable(
                    "Wi-Fi is blocked by the hardware radio switch.",
                ));
            }
            (
                *device,
                if software == "enabled" {
                    Some(nm_networks(command, device, active, action == "scan")?)
                } else {
                    None
                },
            )
        }
        Adapter::Iwd { device, objects } => {
            let powered = objects[device.as_str()][DEVICE]["Powered"]["data"] == true;
            (
                device.as_str(),
                if powered {
                    Some(iwd_networks(command, device, objects, action == "scan")?)
                } else {
                    None
                },
            )
        }
    };
    if power.is_some_and(|enabled| enabled != networks.is_some()) {
        return Err(POWER_FAILED.into());
    }
    let Some(networks) = networks else {
        return Ok(json!({"available":true,"powered":false,"networks":[],"message":DISABLED}));
    };
    if matches!(action, "status" | "scan" | "power") {
        return Ok(response(device, networks));
    }
    let id = args["id"].as_str().ok_or(REFRESH)?;
    let network = networks
        .iter()
        .find(|n| n.id(device) == id)
        .ok_or(REFRESH)?;
    match action {
        "connect" => {
            let password = network.password(args)?;
            let target = network.target.as_deref().ok_or(REFRESH)?;
            match adapter {
                Adapter::Iwd { .. } => iwd_agent::connect(target, password)?,
                Adapter::Nm { .. } => nm_connect(
                    command,
                    device,
                    target,
                    network.profile.as_deref(),
                    password,
                )?,
            }
        }
        "disconnect" if network.connected => {
            match adapter {
                Adapter::Iwd { .. } => iwd(command, &["call", IWD, device, STATION, "Disconnect"])?,
                Adapter::Nm { .. } => {
                    command(NMCLI, &["device", "disconnect", device], None, SHORT)?
                }
            };
        }
        "forget" => {
            let profile = network
                .profile
                .as_deref()
                .ok_or("This Wi-Fi network is not saved.")?;
            match adapter {
                Adapter::Iwd { .. } => iwd(command, &["call", IWD, profile, KNOWN, "Forget"])?,
                Adapter::Nm { .. } => command(
                    NMCLI,
                    &["connection", "delete", "uuid", profile],
                    None,
                    SHORT,
                )?,
            };
        }
        _ => return Err("This Wi-Fi network is not connected.".into()),
    }
    execute(&json!({"action":"status"}), command)
}

enum Adapter<'a> {
    Nm { device: &'a str, active: &'a str },
    Iwd { device: String, objects: Value },
}

impl Adapter<'_> {
    fn set_power(&mut self, command: Command<'_>, enabled: bool) -> Result<(), String> {
        match self {
            Self::Nm { .. } => {
                command(
                    NMCLI,
                    &["radio", "wifi", if enabled { "on" } else { "off" }],
                    None,
                    SHORT,
                )
                .map_err(|_| POWER_FAILED)?;
            }
            Self::Iwd { device, objects } => {
                let adapter = &objects[device.as_str()][DEVICE]["Adapter"]["data"];
                if enabled
                    && let Some(path) = adapter.as_str()
                    && objects[path][ADAPTER]["Powered"]["data"] == false
                {
                    iwd(
                        command,
                        &["set-property", IWD, path, ADAPTER, "Powered", "b", "true"],
                    )
                    .map_err(|_| POWER_FAILED)?;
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

fn nm_device(devices: &str) -> Option<(&str, &str)> {
    devices
        .lines()
        .filter_map(|line| {
            let mut fields = line.split(':');
            let device = fields.next()?;
            let kind = fields.next()?;
            let state = fields.next()?;
            let active = fields.next()?;
            (kind == "wifi" && state != "unmanaged" && !device.starts_with('-'))
                .then_some((device, active, state))
        })
        .max_by_key(|(_, _, state)| (state.starts_with("connected"), *state != "unavailable"))
        .map(|(device, active, _)| (device, active))
}

fn nm_networks(
    command: Command<'_>,
    device: &str,
    active: &str,
    scan: bool,
) -> Result<Vec<Network>, String> {
    // SSID-HEX keeps colons, backslashes, newlines and option-like names
    // from changing the row structure. Only a BSSID or UUID goes back to nmcli.
    let aps = command(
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
    let mut profiles = nm_profiles(command, active)?;
    for ap in aps.lines().filter_map(nm_access_point) {
        let key = (ap.name.clone(), ap.security);
        // Multiple access points can advertise the same network. Prefer the
        // one already in use, otherwise keep the strongest signal.
        profiles
            .entry(key)
            .and_modify(|row| {
                if row.target.is_none()
                    || ap.connected
                    || (!row.connected && ap.signal > row.signal)
                {
                    row.target.clone_from(&ap.target);
                    row.signal = ap.signal;
                    row.connected = ap.connected;
                }
            })
            .or_insert(ap);
    }
    Ok(profiles.into_values().collect())
}

type Profiles = BTreeMap<(String, &'static str), Network>;

fn nm_profiles(command: Command<'_>, active: &str) -> Result<Profiles, String> {
    let saved = command(
        NMCLI,
        &["-t", "-f", "UUID,TYPE", "connection", "show"],
        None,
        SHORT,
    )?;
    // Profile display names can be edited independently of SSIDs. Request
    // only the needed non-secret fields for Wi-Fi profiles in a single call.
    let mut args = vec![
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
    args.extend(uuids.iter().flat_map(|&uuid| ["uuid", uuid]));
    let details = command(NMCLI, &args, None, SHORT)?;
    for block in details.split("\n\n") {
        let field = |key| block.lines().find_map(|line| line.strip_prefix(key));
        let Some(uuid) = field("connection.uuid:") else {
            continue;
        };
        if !uuids.contains(&uuid)
            || field("802-11-wireless.mode:")
                .is_some_and(|mode| !matches!(mode, "" | "infrastructure"))
        {
            continue;
        }
        let security = match field("802-11-wireless-security.key-mgmt:") {
            Some("wpa-psk" | "sae") => WPA,
            Some("wpa-eap" | "wpa-eap-suite-b-192" | "ieee8021x") => ENTERPRISE,
            Some("none") => WEP,
            Some("owe") => OWE,
            Some("") | None => OPEN,
            _ => continue,
        };
        if let Some(name) = field("802-11-wireless.ssid:")
            && let Some(mut row) = network(name, security)
        {
            row.profile = Some(uuid.into());
            let key = (row.name.clone(), security);
            if uuid == active || !profiles.contains_key(&key) {
                profiles.insert(key, row);
            }
        }
    }
    Ok(profiles)
}

fn nm_access_point(line: &str) -> Option<Network> {
    let mut fields = line.splitn(5, ':');
    let connected = fields.next()? == "*";
    let ssid = fields.next()?;
    let signal = fields.next()?.parse::<u8>().ok()?.min(100);
    let security = fields.next()?;
    let bssid = fields.next()?;
    if bssid.len() != 17
        || !bssid
            .split(':')
            .all(|s| s.len() == 2 && s.bytes().all(|b| b.is_ascii_hexdigit()))
        || ssid.len() > 64
        || !ssid.len().is_multiple_of(2)
        || !ssid.is_ascii()
    {
        return None;
    }
    let bytes = (0..ssid.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&ssid[i..i + 2], 16))
        .collect::<Result<Vec<_>, _>>()
        .ok()?;
    let name = String::from_utf8(bytes).ok()?;
    let security = match security {
        "" | "--" => OPEN,
        "WEP" => WEP,
        s if s.contains("802.1X") || s.contains("EAP") => ENTERPRISE,
        s if s.contains("OWE") => OWE,
        s if s.contains("WPA") => WPA,
        _ => return None,
    };
    let mut row = network(&name, security)?;
    row.target = Some(bssid.into());
    row.signal = signal;
    row.connected = connected;
    Some(row)
}

fn nm_connect(
    command: Command<'_>,
    device: &str,
    bssid: &str,
    profile: Option<&str>,
    password: Option<&str>,
) -> Result<(), String> {
    let result = if let Some(uuid) = profile {
        command(
            NMCLI,
            &[
                "--wait",
                "30",
                "connection",
                "up",
                "uuid",
                uuid,
                "ifname",
                device,
            ],
            None,
            CONNECT_TIMEOUT,
        )
    } else {
        let mut args = vec!["--wait", "30"];
        if password.is_some() {
            args.push("--ask");
        }
        args.extend([
            "device", "wifi", "connect", bssid, "ifname", device, "private", "yes",
        ]);
        let input = password.map(|p| format!("{p}\n"));
        command(
            NMCLI,
            &args,
            input.as_deref().map(str::as_bytes),
            CONNECT_TIMEOUT,
        )
    };
    result.map(|_| ()).map_err(|_| JOIN_FAILED.to_owned())
}

const IWD: &str = "net.connman.iwd";
const DEVICE: &str = "net.connman.iwd.Device";
const STATION: &str = "net.connman.iwd.Station";
const ADAPTER: &str = "net.connman.iwd.Adapter";
const NETWORK: &str = "net.connman.iwd.Network";
const KNOWN: &str = "net.connman.iwd.KnownNetwork";

fn iwd(command: Command<'_>, args: &[&str]) -> Result<String, String> {
    let mut options = vec![
        "--system",
        "--json=short",
        "--auto-start=no",
        "--allow-interactive-authorization=no",
    ];
    options.extend_from_slice(args);
    command("/usr/bin/busctl", &options, None, SHORT)
}

fn bus_reply(command: Command<'_>, args: &[&str]) -> Result<Value, String> {
    let mut reply: Value = serde_json::from_str(&iwd(command, args)?)
        .map_err(|_| "Cannot read the Wi-Fi service reply.")?;
    reply
        .get_mut("data")
        .map(Value::take)
        .ok_or_else(|| "Missing Wi-Fi service reply.".into())
}

fn iwd_objects(command: Command<'_>) -> Result<Value, String> {
    let mut data = bus_reply(
        command,
        &[
            "call",
            IWD,
            "/",
            "org.freedesktop.DBus.ObjectManager",
            "GetManagedObjects",
        ],
    )?;
    data.get_mut(0)
        .filter(|o| o.is_object())
        .map(Value::take)
        .ok_or_else(|| "Cannot read iwd devices.".into())
}

fn iwd_device(objects: &Value) -> Option<String> {
    objects
        .as_object()?
        .iter()
        .filter(|(_, o)| o[DEVICE]["Mode"]["data"] == "station" || o[STATION].is_object())
        .max_by_key(|(_, o)| {
            (
                o[STATION]["State"]["data"] == "connected",
                o[DEVICE]["Powered"]["data"] == true,
            )
        })
        .map(|(path, _)| path.clone())
}

fn iwd_networks(
    command: Command<'_>,
    device: &str,
    objects: &Value,
    scan: bool,
) -> Result<Vec<Network>, String> {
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
    let ordered = bus_reply(
        command,
        &["call", IWD, device, STATION, "GetOrderedNetworks"],
    )?;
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
        if let Some(mut row) = iwd_row(network) {
            row.target = Some(path.into());
            row.profile = network["KnownNetwork"]["data"].as_str().map(str::to_owned);
            row.connected = network["Connected"]["data"] == true
                && (state == "connected" || state == "roaming");
            // GetOrderedNetworks reports hundredths of dBm. Use -100..-50 dBm.
            let strength = pair[1].as_i64().unwrap_or(-10_000).clamp(-10_000, -5_000);
            row.signal = ((strength + 10_000) / 50) as u8;
            networks.push(row);
        }
    }
    for (path, interfaces) in objects.as_object().ok_or("Cannot read iwd profiles.")? {
        if let Some(mut row) = iwd_row(&interfaces[KNOWN])
            && !networks.iter().any(|n| n.profile.as_ref() == Some(path))
        {
            row.profile = Some(path.clone());
            networks.push(row);
        }
    }
    Ok(networks)
}

fn iwd_row(properties: &Value) -> Option<Network> {
    let name = properties["Name"]["data"].as_str()?;
    let security = match properties["Type"]["data"].as_str()? {
        "open" => OPEN,
        "psk" => WPA,
        "8021x" => ENTERPRISE,
        "wep" => WEP,
        _ => return None,
    };
    network(name, security)
}

fn network(name: &str, security: &'static str) -> Option<Network> {
    if name.is_empty() || name.len() > 32 || name.chars().any(char::is_control) {
        return None;
    }
    Some(Network {
        name: name.to_owned(),
        security,
        target: None,
        profile: None,
        connected: false,
        signal: 0,
    })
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
    type Str = *const c_char;
    type Release = unsafe extern "C" fn(Handle) -> Handle;
    struct Owned(Handle, Release);
    impl Drop for Owned {
        fn drop(&mut self) {
            // SAFETY: each handle owns one reference and its corresponding
            // release function. All handles drop before the library.
            unsafe { (self.1)(self.0) };
        }
    }

    pub(super) fn connect(network: &str, password: Option<&str>) -> Result<(), String> {
        const AGENT: &CStr = c"/puffinbay/wifi";
        const UNAVAILABLE: &str = "Wi-Fi authentication needs systemd's D-Bus library.";
        if password.is_some_and(|p| !p.is_ascii() || p.len() > 63) {
            return Err(
                "iwd accepts Wi-Fi passphrases of 8 to 63 printable ASCII characters.".into(),
            );
        }
        let path = CString::new(network).map_err(|_| JOIN_FAILED)?;
        let mut secret = password
            .map(CString::new)
            .transpose()
            .map_err(|_| JOIN_FAILED)?;
        // SAFETY: symbol types match <systemd/sd-bus.h>. The library stays
        // loaded throughout the call. No handle leaves this worker or is
        // shared. All C string inputs outlive the calls that use them.
        unsafe {
            let lib = Library::new("libsystemd.so.0").map_err(|_| UNAVAILABLE)?;
            macro_rules! symbols {
                ($($name:ident($($args:tt)*) -> $ret:ty;)*) => {
                    $(let $name = *lib.get::<unsafe extern "C" fn($($args)*) -> $ret>(
                        concat!("sd_bus_", stringify!($name)).as_bytes()
                    ).map_err(|_| UNAVAILABLE)?;)*
                };
            }
            symbols! {
                open_system(*mut Handle) -> i32;
                close_unref(Handle) -> Handle;
                message_unref(Handle) -> Handle;
                set_method_call_timeout(Handle, u64) -> i32;
                call_method(Handle, Str, Str, Str, Str, Handle, *mut Handle, Str, ...) -> i32;
                message_get_sender(Handle) -> Str;
                message_get_path(Handle) -> Str;
                message_new_method_call(Handle, *mut Handle, Str, Str, Str, Str) -> i32;
                send(Handle, Handle, *mut u64) -> i32;
                process(Handle, *mut Handle) -> i32;
                wait(Handle, u64) -> i32;
                message_get_reply_cookie(Handle, *mut u64) -> i32;
                message_is_method_error(Handle, Str) -> i32;
                message_is_method_call(Handle, Str, Str) -> i32;
                message_read(Handle, Str, ...) -> i32;
                message_sensitive(Handle) -> i32;
                reply_method_return(Handle, Str, ...) -> i32;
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
            let until = Instant::now() + CONNECT_TIMEOUT;
            while Instant::now() < until {
                let mut msg = Owned(null_mut(), message_unref);
                match process(bus.0, &mut msg.0) {
                    ..0 => return Err(JOIN_FAILED.into()),
                    0 => {
                        let remaining = until.saturating_duration_since(Instant::now());
                        if wait(bus.0, remaining.as_micros() as u64) < 0 {
                            return Err(JOIN_FAILED.into());
                        }
                        continue;
                    }
                    _ => {}
                }
                // These borrowed strings are valid while msg is alive.
                if msg.0.is_null()
                    || message_get_sender(msg.0).is_null()
                    || CStr::from_ptr(message_get_sender(msg.0)) != CStr::from_ptr(owner)
                {
                    continue;
                }
                let mut serial = 0;
                if message_get_reply_cookie(msg.0, &mut serial) >= 0 && serial == cookie {
                    return if message_is_method_error(msg.0, null()) == 0 {
                        Ok(())
                    } else {
                        Err(JOIN_FAILED.into())
                    };
                }
                let agent = c"net.connman.iwd.Agent".as_ptr();
                if message_is_method_call(msg.0, agent, c"RequestPassphrase".as_ptr()) > 0 {
                    let mut requested: Str = null();
                    if message_get_path(msg.0).is_null()
                        || CStr::from_ptr(message_get_path(msg.0)) != AGENT
                        || message_read(msg.0, c"o".as_ptr(), &mut requested as *mut Str) <= 0
                        || requested.is_null()
                        || CStr::from_ptr(requested) != path.as_c_str()
                    {
                        return Err(JOIN_FAILED.into());
                    }
                    let password = secret
                        .take()
                        .ok_or("Forget this network and enter its password again.")?;
                    // sd-bus propagates this flag to replies and clears their payload on release.
                    if message_sensitive(msg.0) < 0
                        || reply_method_return(msg.0, c"s".as_ptr(), password.as_ptr()) < 0
                    {
                        return Err(JOIN_FAILED.into());
                    }
                } else if message_is_method_call(msg.0, agent, null()) > 0 {
                    // Cancel, Release and enterprise-agent requests all end
                    // this attempt without sending any credentials.
                    return Err(
                        "Wi-Fi authentication stopped. Check the network in system settings."
                            .into(),
                    );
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
        for bad in [
            json!({"action":"shell"}),
            json!({"action":"power","enabled":"false"}),
        ] {
            assert!(
                execute(&bad, &|_, _, _, _| panic!(
                    "invalid request reached a radio"
                ))
                .is_err()
            );
        }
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
                        objects["/old"] =
                            json!({(KNOWN):{"Name":{"data":"Old"},"Type":{"data":"open"}}});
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
        assert_eq!(rows[1]["in_range"], false);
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
    fn nm_prefers_connected_access_point_and_activates_by_uuid() {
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
                return Ok(format!(
                    "eth0:ethernet:connected:\nwlan0:wifi:connected:{ID}\n"
                ));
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
        assert_eq!(rows[0]["signal"], 95);
        assert_eq!(rows[1]["secure"], false);
        assert_eq!(rows[1]["saved"], false);
        let result = execute(&json!({"action":"connect","id":rows[0]["id"]}), &command).unwrap();
        assert_eq!(result["networks"][0]["signal"], 40);
        assert_eq!(result["networks"][0]["connected"], true);
    }

    #[test]
    fn new_password_only_travels_over_private_stdin_and_errors_are_redacted() {
        let mut row = network("--help", WPA).unwrap();
        row.target = Some("11:22:33:44:55:66".into());
        for invalid in ["short", "first\nsecond", "invalid\0input"] {
            assert!(row.password(&json!({"password":invalid})).is_err());
        }
        let request = json!({"password":"example $' test"});
        let result = nm_connect(
            &|program, args, input, _| {
                assert_eq!(program, NMCLI);
                assert!(args.contains(&"--ask"));
                assert!(!args.contains(&"--help"));
                assert!(!args.join(" ").contains("example"));
                assert_eq!(input, Some("example $' test\n".as_bytes()));
                Err(request.to_string())
            },
            "wlan0",
            row.target.as_ref().unwrap(),
            None,
            row.password(&request).unwrap(),
        );
        assert_eq!(result.unwrap_err(), JOIN_FAILED);
        for unsupported in [ENTERPRISE, WEP] {
            row.security = unsupported;
            assert!(row.password(&request).is_err());
        }
        row.security = OWE;
        assert_eq!(row.password(&request).unwrap(), None);
    }
}

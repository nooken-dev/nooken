//! BlueZ on the default controller. All commands run in a background job.
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, BTreeSet},
    time::Duration,
};

const CTL: &str = "/usr/bin/bluetoothctl";
const RFKILL: &str = "/usr/bin/rfkill";
const SHORT: Duration = Duration::from_secs(3);
const POWER_FAILED: &str =
    "Could not change Bluetooth power. Check the radio switch and system permissions.";
const REFRESH: &str = "This device changed. Scan again and select it.";
const UNAVAILABLE: &str =
    "Bluetooth is unavailable. Check the adapter, Bluetooth service and bluez-utils.";
const PAIR_FAILED: &str = "Pairing failed. Put the device in pairing mode and scan again. For a PIN or confirmation, pair in system Bluetooth settings.";
const SCAN_FAILED: &str = "Bluetooth discovery could not start. Check the adapter and try again.";
type Command<'a> = &'a dyn Fn(&str, &[&str], Option<&[u8]>, Duration) -> Result<String, String>;

pub(crate) fn run(args: &Value) -> Result<Value, String> {
    execute(args, &crate::wireless::command)
}

fn power(command: Command<'_>) -> Option<bool> {
    let output = command(CTL, &["show"], None, SHORT).ok()?;
    output.lines().find_map(|line| match line.trim() {
        "Powered: yes" => Some(true),
        "Powered: no" => Some(false),
        _ => None,
    })
}

// Omarchy can leave a software block on the controller. Only lift it for
// explicit power-on, and never guess between radios or toggle a platform switch.
fn unblock(command: Command<'_>) -> Result<(), String> {
    let switches = command(
        RFKILL,
        &[
            "--raw",
            "--noheadings",
            "--output",
            "ID,DEVICE,SOFT,HARD",
            "list",
            "bluetooth",
        ],
        None,
        SHORT,
    )?;
    let mut controllers = switches.lines().filter_map(|line| {
        let mut fields = line.split_whitespace();
        let id = fields.next()?.parse::<u32>().ok()?;
        fields.next()?.strip_prefix("hci")?.parse::<u32>().ok()?;
        Some((id, fields.next()?, fields.next()?))
    });
    let (Some((id, "blocked", "unblocked")), None) = (controllers.next(), controllers.next())
    else {
        return Err(POWER_FAILED.into());
    };
    command(RFKILL, &["unblock", &id.to_string()], None, SHORT)?;
    Ok(())
}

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

fn execute(args: &Value, command: Command<'_>) -> Result<Value, String> {
    let action = args["action"].as_str().unwrap_or("");
    let id = match action {
        "pair" | "connect" | "disconnect" | "forget" => {
            Some(args["id"].as_str().and_then(address).ok_or(REFRESH)?)
        }
        "status" | "scan" | "power" => None,
        _ => return Err("Unknown Bluetooth action.".into()),
    };
    let desired = if action == "power" {
        Some(
            args["enabled"]
                .as_bool()
                .ok_or("Choose a Bluetooth power state.")?,
        )
    } else {
        None
    };
    let unavailable =
        || json!({"available":false, "powered":false, "devices":[], "message":UNAVAILABLE});
    let Some(mut on) = power(command) else {
        return Ok(unavailable());
    };
    if let Some(enabled) = desired
        && enabled != on
    {
        set_power(command, enabled)?;
        on = enabled;
    }
    if !on {
        return Ok(
            json!({"available":true, "powered":false, "devices":[], "message":"Bluetooth is turned off."}),
        );
    }

    let mut seen = BTreeSet::new();
    if action == "scan" {
        // Keep the client alive for discovery. Its exit releases only its
        // own BlueZ session, leaving other clients' scans alone.
        let output = command(
            CTL,
            &["--timeout", "6", "scan", "on"],
            None,
            Duration::from_secs(9),
        )
        .map_err(|_| SCAN_FAILED)?;
        seen = sightings(&output)?;
    }
    let list = |args: &[&str]| command(CTL, args, None, SHORT).map(|out| listed(&out));
    let mut paired = list(&["devices", "Paired"])?;
    let mut connected = list(&["devices", "Connected"])?;
    if let Some(id) = id {
        let known = paired.contains_key(&id);
        let online = connected.contains_key(&id);
        let (verb, seconds, failure) = match action {
            // Never re-pair an existing bond or supply PINs/confirmations.
            // BlueZ may use the desktop's own authentication agent.
            "pair" if !known && list(&["devices"])?.contains_key(&id) => ("pair", 20, PAIR_FAILED),
            "connect" if known && !online => (
                "connect",
                15,
                "Could not connect. Wake the device and try again.",
            ),
            "disconnect" if online => ("disconnect", 8, "Could not disconnect this device."),
            "forget" if known => ("remove", 8, "Could not forget this device."),
            _ => return Err(REFRESH.into()),
        };
        let output =
            command(CTL, &[verb, &id], None, Duration::from_secs(seconds)).map_err(|_| failure)?;
        let previous = paired;
        paired = list(&["devices", "Paired"])?;
        connected = list(&["devices", "Connected"])?;
        let changed = match action {
            // A private LE address can resolve to a different identity when
            // pairing. Require both BlueZ success and a new bond in that case.
            "pair" => {
                paired.contains_key(&id)
                    || (output.lines().any(|l| l.trim() == "Pairing successful")
                        && paired.keys().any(|key| !previous.contains_key(key)))
            }
            "connect" => connected.contains_key(&id),
            "disconnect" => !connected.contains_key(&id),
            "forget" => !paired.contains_key(&id) && !connected.contains_key(&id),
            _ => false,
        };
        if !changed {
            return Err(failure.into());
        }
    }
    if !matches!(action, "status" | "power") {
        match power(command) {
            None => return Ok(unavailable()),
            Some(false) => return Ok(json!({"available":true,"powered":false,"devices":[]})),
            Some(true) => (),
        }
    }
    let mut names = paired.clone();
    names.extend(connected.clone());
    if !seen.is_empty() {
        names.extend(
            list(&["devices"])?
                .into_iter()
                .filter(|(id, _)| seen.contains(id)),
        );
    }
    let mut devices = Vec::new();
    for (id, name) in names {
        let paired = paired.contains_key(&id);
        let connected = connected.contains_key(&id);
        let nearby = seen.contains(&id);
        devices.push(
            json!({"id":id, "name":name, "paired":paired, "connected":connected, "nearby":nearby}),
        );
    }
    Ok(json!({"available":true,"powered":true,"devices":devices}))
}

fn address(value: &str) -> Option<String> {
    (value.len() == 17
        && value.bytes().enumerate().all(|(i, b)| {
            if i % 3 == 2 {
                b == b':'
            } else {
                b.is_ascii_hexdigit()
            }
        }))
    .then(|| value.to_ascii_uppercase())
}

fn listed(output: &str) -> BTreeMap<String, String> {
    output
        .lines()
        .filter_map(|line| {
            let device = line.strip_prefix("Device ")?;
            let (id, alias) = device.split_once(' ').unwrap_or((device, ""));
            let id = address(id)?;
            let mut name: String = alias
                .trim()
                .chars()
                .filter(|ch| !ch.is_control())
                .take(128)
                .collect();
            if name.is_empty() {
                name.clone_from(&id);
            }
            Some((id, name))
        })
        .collect()
}

// BlueZ caches devices after they leave. Only new objects and fresh signal
// reports during this discovery session are evidence of a nearby device.
fn sightings(output: &str) -> Result<BTreeSet<String>, String> {
    let mut lines = output.lines();
    if !lines.any(|line| line.trim() == "Discovery started") {
        // With --timeout even a failed StartDiscovery may exit successfully.
        return Err(SCAN_FAILED.into());
    }
    let mut seen = BTreeSet::new();
    for line in lines {
        // Only the event tag contains BlueZ's optional ANSI colour sequences.
        let Some((tag, device)) = line
            .trim()
            .strip_prefix('[')
            .and_then(|line| line.split_once("] Device "))
        else {
            continue;
        };
        let (id, detail) = device.split_once(' ').unwrap_or((device, ""));
        let Some(id) = address(id) else { continue };
        if tag.contains("DEL") {
            seen.remove(&id);
        } else if tag.contains("NEW")
            || (tag.contains("CHG") && detail.starts_with("RSSI: ") && !detail.ends_with("nil"))
        {
            seen.insert(id);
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
        for output in [
            Err("missing".into()),
            Ok("No default controller available".into()),
            Ok(OFF.into()),
        ] {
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
    fn explicit_power_on_can_lift_an_unambiguous_software_block() {
        let enabled = Cell::new(false);
        let reply = execute(
            &json!({"action":"power","enabled":true}),
            &|tool, args, _, _| match (tool, args) {
                (CTL, ["show"]) => Ok(if enabled.get() { ON } else { OFF }.into()),
                (CTL, ["power", "on"]) => Err("blocked".into()),
                (RFKILL, [.., "list", "bluetooth"]) => {
                    Ok("2 platform_bt unblocked unblocked\n17 hci0 blocked unblocked\n".into())
                }
                (RFKILL, ["unblock", "17"]) => {
                    enabled.set(true);
                    Ok(String::new())
                }
                (CTL, ["devices", _]) => Ok(String::new()),
                _ => panic!("unexpected command {tool} {args:?}"),
            },
        )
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
                ["devices"] => format!(
                    "{DEVICE}Device 01:02:03:04:05:06 Cached\nDevice 21:22:33:44:55:66 Removed\n"
                ),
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

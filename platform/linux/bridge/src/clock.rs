//! Clock reads and non-interactive writes run on the native job queue.
//! A separate, explicit terminal action can retry only a validated write.
use serde::Deserialize;
use serde_json::{Value, json};
use std::{fs::File, io::Read, path::Path, time::Duration};

const TIMEDATECTL: &str = "/usr/bin/timedatectl";
const INVALID: &str = "Invalid clock request.";
const UNAVAILABLE: &str = "Could not read the system clock. Check that timedated is running.";
const INVALID_TIME: &str = "Enter a valid date from 1970 and a 24-hour time.";

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum Request<'a> {
    Status {},
    Zones {},
    Timezone { value: &'a str },
    Ntp { value: bool },
    Time { value: &'a str },
}

fn valid_zone(zone: &str) -> bool {
    zone.len() <= 255
        && zone.split('/').all(|part| {
            part.starts_with(|c: char| c.is_ascii_alphabetic())
                && part
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"_+-".contains(&b))
        })
}

fn installed_zone(zone: &str) -> bool {
    let mut magic = [0; 4];
    File::open(Path::new("/usr/share/zoneinfo").join(zone))
        .and_then(|mut file| file.read_exact(&mut magic))
        .is_ok()
        && &magic == b"TZif"
}

// timedatectl also accepts relative times and special names. Only allow
// the editor's exact local YYYY-MM-DD HH:MM:SS format in either path.
fn valid_time(value: &str) -> bool {
    if value.len() != 19
        || !value.bytes().enumerate().all(|(i, b)| match i {
            4 | 7 => b == b'-',
            10 => b == b' ',
            13 | 16 => b == b':',
            _ => b.is_ascii_digit(),
        })
    {
        return false;
    }
    let number = |range: std::ops::Range<usize>| value[range].parse::<u32>().unwrap_or_default();
    let year = number(0..4);
    let days = match number(5..7) {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if year.is_multiple_of(400) || (year.is_multiple_of(4) && !year.is_multiple_of(100)) => {
            29
        }
        2 => 28,
        _ => return false,
    };
    year >= 1970
        && (1..=days).contains(&number(8..10))
        && number(11..13) < 24
        && number(14..16) < 60
        && number(17..19) < 60
}

fn change(request: Request<'_>, installed: impl Fn(&str) -> bool) -> Result<[&str; 2], String> {
    match request {
        Request::Timezone { value } if valid_zone(value) && installed(value) => {
            Ok(["set-timezone", value])
        }
        Request::Timezone { .. } => Err("Choose an installed time zone.".into()),
        Request::Ntp { value } => Ok(["set-ntp", if value { "true" } else { "false" }]),
        Request::Time { value } if valid_time(value) => Ok(["set-time", value]),
        Request::Time { .. } => Err(INVALID_TIME.into()),
        _ => Err(INVALID.into()),
    }
}

pub(crate) fn privileged(args: &Value) -> Result<Vec<String>, String> {
    let request = Request::deserialize(args).map_err(|_| INVALID)?;
    let [verb, value] = change(request, installed_zone)?;
    Ok(["/usr/bin/sudo", TIMEDATECTL, verb, value]
        .map(String::from)
        .into())
}

pub(crate) fn run(args: &Value) -> Result<Value, String> {
    let result = execute(args, installed_zone, |argv| {
        crate::system::command(TIMEDATECTL, argv, None, Duration::from_secs(5))
    })?;
    if result.get("timezone").is_some() {
        // Godot uses localtime_r, which can keep the previous /etc/localtime
        // cached. Refresh libc after direct changes and after a terminal retry.
        unsafe extern "C" {
            fn tzset();
        }
        // SAFETY: tzset takes no arguments and we never modify the environment.
        unsafe { tzset() };
    }
    Ok(result)
}

fn execute(
    args: &Value,
    installed: impl Fn(&str) -> bool,
    call: impl Fn(&[&str]) -> Result<String, String>,
) -> Result<Value, String> {
    let status = || {
        let output = call(&["--no-ask-password", "show"]).map_err(|_| UNAVAILABLE)?;
        parse_status(&output).ok_or_else(|| UNAVAILABLE.to_owned())
    };
    let request = Request::deserialize(args).map_err(|_| INVALID)?;
    match request {
        Request::Status {} => return status(),
        Request::Zones {} => {
            let text = call(&["--no-pager", "list-timezones"])
                .map_err(|_| "Could not list the installed time zones.")?;
            let mut zones: Vec<_> = text.lines().filter(|zone| valid_zone(zone)).collect();
            if zones.is_empty() {
                return Err("No installed time zones found.".into());
            }
            zones.sort_unstable();
            zones.dedup();
            return Ok(json!({"zones":zones}));
        }
        _ => {}
    }
    let [verb, value] = change(request, installed)?;
    let current = status()?;
    if verb == "set-time" && current["ntp"] == true {
        return Err("Turn off automatic time before setting the clock manually.".into());
    }
    if verb == "set-ntp" && current["can_ntp"] == false {
        return Err("No network time service is available.".into());
    }
    if call(&["--no-ask-password", verb, value]).is_err() {
        return Ok(json!({"needs_auth":true}));
    }
    status()
}

fn parse_status(output: &str) -> Option<Value> {
    let prop = |key: &str| output.lines().find_map(|line| line.strip_prefix(key));
    let flag = |key| match prop(key)? {
        "yes" => Some(true),
        "no" => Some(false),
        _ => None,
    };
    let zone = prop("Timezone=")?;
    if !valid_zone(zone) {
        return None;
    }
    Some(json!({
        "timezone":zone, "ntp":flag("NTP=")?, "can_ntp":flag("CanNTP=")?,
        "synchronized":flag("NTPSynchronized=")?
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;

    const STATUS: &str = "Timezone=Asia/Shanghai\nCanNTP=yes\nNTP=no\nNTPSynchronized=no\n";

    #[test]
    fn reads_machine_properties_and_filters_zone_names() {
        assert_eq!(
            parse_status(STATUS).unwrap(),
            json!({
                "timezone":"Asia/Shanghai", "ntp":false, "can_ntp":true, "synchronized":false
            })
        );
        assert!(parse_status(&STATUS.replace("NTP=no", "NTP=?")).is_none());
        assert!(parse_status("Timezone=UTC\n").is_none());
        let zones = execute(
            &json!({"action":"zones"}),
            |_| false,
            |argv| {
                assert_eq!(argv, ["--no-pager", "list-timezones"]);
                Ok("UTC\n--help\nAmerica/New_York\n../home\nEtc/GMT+8\nUTC\n".into())
            },
        )
        .unwrap();
        assert_eq!(
            zones,
            json!({"zones":["America/New_York","Etc/GMT+8","UTC"]})
        );
    }

    #[test]
    fn rejects_malformed_requests_and_impossible_dates_before_execution() {
        for bad in [
            json!({"action":"ntp","value":"true"}),
            json!({"action":"ntp","value":true,"command":"reboot"}),
            json!({"action":"timezone","value":"--help"}),
            json!({"action":"timezone","value":"/etc/passwd"}),
            json!({"action":"timezone","value":"Etc/../zoneinfo"}),
            json!({"action":"timezone","value":"UTC;id"}),
            json!({"action":"timezone","value":"Asia/Atlantis"}),
            json!({"action":"time","value":"now"}),
            json!({"action":"time","value":"2100-02-29 01:23:45"}),
            json!({"action":"time","value":"2024-04-31 23:59:59"}),
            json!({"action":"time","value":"2024-01-01 24:00:00"}),
            json!({"action":"time","value":"2024-01-01 00:60:00"}),
            json!({"action":"time","value":"2024-01-01 00:00:60"}),
            json!({"action":"time","value":"2024-01-01 00:00:00 UTC"}),
        ] {
            assert!(execute(&bad, |_| false, |_| panic!("unexpected call")).is_err());
            assert!(privileged(&bad).is_err());
        }
        assert!(privileged(&json!({"action":"status"})).is_err());
        assert!(privileged(&json!({"action":"zones"})).is_err());
    }

    #[test]
    fn verifies_ntp_state_and_reports_the_readback() {
        let active = STATUS.replace("NTP=no", "NTP=yes");
        let changed = Cell::new(false);
        let result = execute(
            &json!({"action":"ntp","value":true}),
            |_| false,
            |argv| match argv {
                ["--no-ask-password", "show"] if changed.get() => Ok(active.clone()),
                ["--no-ask-password", "show"] => Ok(STATUS.into()),
                ["--no-ask-password", "set-ntp", "true"] => {
                    changed.set(true);
                    Ok(String::new())
                }
                _ => panic!("unexpected call {argv:?}"),
            },
        )
        .unwrap();
        assert_eq!(result["ntp"], true);
        assert_eq!(result["synchronized"], false);
        for (request, status) in [
            (
                json!({"action":"time","value":"2000-02-29 01:23:45"}),
                active,
            ),
            (
                json!({"action":"ntp","value":true}),
                STATUS.replace("CanNTP=yes", "CanNTP=no"),
            ),
        ] {
            assert!(
                execute(
                    &request,
                    |_| false,
                    |argv| {
                        assert_eq!(argv, ["--no-ask-password", "show"]);
                        Ok(status.clone())
                    }
                )
                .is_err()
            );
        }
    }

    #[test]
    fn blocked_changes_offer_an_explicit_terminal_retry() {
        let time = "2000-02-29 01:23:45";
        let args = json!({"action":"time","value":time});
        assert_eq!(
            privileged(&args).unwrap(),
            ["/usr/bin/sudo", TIMEDATECTL, "set-time", time]
        );
        for (request, verb, value) in [
            (args, "set-time", time),
            (json!({"action":"ntp","value":false}), "set-ntp", "false"),
            (
                json!({"action":"timezone","value":"America/New_York"}),
                "set-timezone",
                "America/New_York",
            ),
        ] {
            let response = execute(
                &request,
                |zone| zone == "America/New_York",
                |argv| {
                    if argv == ["--no-ask-password", "show"] {
                        return Ok(STATUS.into());
                    }
                    assert_eq!(argv, ["--no-ask-password", verb, value]);
                    Err("blocked".into())
                },
            )
            .unwrap();
            assert_eq!(response, json!({"needs_auth":true}));
        }
    }
}

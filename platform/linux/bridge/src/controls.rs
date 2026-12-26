//! Host controls run on the native job queue. Polling only reads sysfs and
//! the two PipeWire defaults. Device and policy discovery happens on demand.
use serde::Deserialize;
use serde_json::{Value, json};

use std::{
    fs,
    path::{Path, PathBuf},
    time::Duration,
};

const WPCTL: &str = "/usr/bin/wpctl";
const SINK: &str = "@DEFAULT_AUDIO_SINK@";
const SOURCE: &str = "@DEFAULT_AUDIO_SOURCE@";
const PACTL: &str = "/usr/bin/pactl";
const PROFILES: &str = "/usr/bin/powerprofilesctl";
const BRIGHTNESS: &str = "/usr/bin/brightnessctl";
const LOGIN: &str = "/usr/bin/loginctl";
const LOCKER: &str = "/usr/bin/swaylock";
const SYSTEMCTL: &str = "/usr/bin/systemctl";
const UNAVAILABLE: &str = "Open Landside in a local Linux desktop to use system controls.";
const CHANGED: &str = "The audio device changed. Refresh and choose it again.";
const INVALID: &str = "Invalid system control request.";
const POWER_FAILED: &str = "The system blocked this action. Check permissions and active apps.";

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum Request<'a> {
    Status {},
    Summary {},
    PowerSource {},
    Volume { value: u8 },
    MicVolume { value: u8 },
    Mute { value: bool },
    MicMute { value: bool },
    Output { value: &'a str },
    Input { value: &'a str },
    Brightness { value: u8 },
    Profile { value: &'a str },
    LockProvider { value: &'a str },
    Lock {},
    Suspend { confirmed: bool },
    Restart { confirmed: bool },
    Shutdown { confirmed: bool },
}

type Command<'a> = &'a dyn Fn(&str, &[&str], Option<&[u8]>, Duration) -> Result<String, String>;

struct Controls<'a> {
    command: Command<'a>,
    root: &'a Path,
    desktop: bool,
}

pub(crate) fn run(args: &Value) -> Result<Value, String> {
    Controls {
        command: &crate::system::command,
        root: Path::new("/"),
        desktop: super::local().is_ok(),
    }
    .execute(args)
}

impl Controls<'_> {
    fn execute(&self, args: &Value) -> Result<Value, String> {
        use Request::*;

        let request = Request::deserialize(args).map_err(|_| INVALID)?;

        match request {
            Summary {} => return Ok(self.status(false)),
            Status {} => return Ok(self.status(true)),
            PowerSource {} => return Ok(json!({"source":self.power_source()})),
            _ if !self.desktop => return Err(UNAVAILABLE.into()),
            Volume { value } => self.volume(SINK, value)?,
            MicVolume { value } => self.volume(SOURCE, value)?,
            Mute { value } => self.mute(SINK, value)?,
            MicMute { value } => self.mute(SOURCE, value)?,
            Output { value } => self.select(false, value)?,
            Input { value } => self.select(true, value)?,

            Brightness { value } => {

                if !(1..=100).contains(&value) {
                    return Err(INVALID.into());
                }

                let (id, _) = self.backlight().ok_or("No display backlight found.")?;

                self.call(
                    BRIGHTNESS,
                    &["-c", "backlight", "-d", &id, "--min-value=1", "set", &format!("{value}%")],
                )
                .map_err(|_| "Could not change display brightness. Check backlight permissions.")?;

            }

            Profile { value } => {

                if !self.profiles().0.iter().any(|name| name == value) {
                    return Err("Choose an available power profile.".into());
                }

                self.call(PROFILES, &["set", value])
                    .map_err(|_| "Could not change the power profile.")?;

            }

            Suspend { confirmed: false } | Restart { confirmed: false } | Shutdown { confirmed: false } => {
                return Err("Confirm this action first.".into());
            }

            LockProvider { value } => {

                if !matches!(value, "system" | "puffin-bay" | "omarchy" | "swaylock" | "custom") {
                    return Err(INVALID.into());
                }

                let program = self.lock_program().filter(|_| self.session().is_some()).ok_or(UNAVAILABLE)?;

                self.call(&program, &["--set-provider", value])
                    .map_err(|_| "This lock screen is unavailable. Check the desktop locker and PAM setup.")?;
                return Ok(json!({"lock_screen":self.lock_status(&program)?, "can_suspend":self.allowed("CanSuspend")}));

            }

            Lock {} => {

                let id = self.session().ok_or(UNAVAILABLE)?;

                if let Some(program) = self.lock_program() {
                    (self.command)(&program, &["--game-lock"], Some(b""), Duration::from_secs(5))
                        .map_err(|_| "The selected locker could not lock this session.")?;
                } else {
                    self.call(LOGIN, &["lock-session", &id])
                        .map_err(|_| "Could not lock this session.")?;
                }

                return Ok(json!({"action":"lock", "success":true}));

            }

            Suspend { .. } => return self.power("suspend", "CanSuspend", "suspend"),
            Restart { .. } => return self.power("restart", "CanReboot", "reboot"),
            Shutdown { .. } => return self.power("shutdown", "CanPowerOff", "poweroff"),
        }

        Ok(self.status(matches!(request, Output { .. } | Input { .. } | Profile { .. })))
    }

    fn call(&self, program: &str, args: &[&str]) -> Result<String, String> {
        (self.command)(program, args, None, Duration::from_secs(2))
    }

    fn installed(&self, program: &str) -> bool {
        self.root.join(program.trim_start_matches('/')).is_file()
    }

    fn lock_program(&self) -> Option<String> {
        (self.root == Path::new("/"))
            .then(|| std::env::var("PUFFIN_LOCK_PROGRAM").ok())
            .flatten()
            .filter(|path| Path::new(path).is_absolute() && Path::new(path).is_file())
    }

    fn lock_status(&self, program: &str) -> Result<Value, String> {
        let data = self
            .call(program, &["--status"])
            .map_err(|_| "Could not read the desktop lock screen setting.")?;

        serde_json::from_str(&data).map_err(|_| "Could not read the desktop lock screen setting.".into())
    }

    fn status(&self, full: bool) -> Value {
        let mut status = json!({
            "available":self.desktop, "message":if self.desktop { "" } else { UNAVAILABLE },
            "volume":-1, "muted":false, "mic_volume":-1, "mic_muted":false, "brightness":-1,
            "battery":-1, "battery_status":"", "ac":null, "laptop":false,
        });

        if self.desktop {

            for (target, level, muted) in [(SINK, "volume", "muted"), (SOURCE, "mic_volume", "mic_muted")] {
                if let Ok(output) = self.call(WPCTL, &["get-volume", target])
                    && let Some((percent, mute)) = parse_volume(&output)
                {

                    status[level] = json!(percent);
                    status[muted] = json!(mute);

                }
            }

            self.supply_status(&mut status);

            if let Some((_, level)) = self.backlight() {
                status["brightness"] = json!(level);
            }

        }

        if full {

            let (profiles, profile) = if self.desktop { self.profiles() } else { Default::default() };

            status["profiles"] = json!(profiles);
            status["profile"] = json!(profile);

            for (input, list, current, getter) in [
                (false, "outputs", "output", "get-default-sink"),
                (true, "inputs", "input", "get-default-source"),
            ] {

                let devices = if self.desktop { self.devices(input) } else { vec![] };

                let default = if devices.is_empty() {
                    String::new()
                } else {
                    self.call(PACTL, &[getter]).unwrap_or_default()
                };

                status[current] = json!(default.trim());
                status[list] = Value::Array(devices);

            }

            let local = self.desktop && self.session().is_some();

            status["can_lock"] = json!(local);
            status["can_suspend"] = json!(local && self.allowed("CanSuspend"));
            status["can_restart"] = json!(local && self.allowed("CanReboot"));
            status["can_shutdown"] = json!(local && self.allowed("CanPowerOff"));

            if local && let Some(program) = self.lock_program() {
                status["lock_screen"] = self.lock_status(&program).unwrap_or(Value::Null);
            }

        }

        status
    }

    fn volume(&self, target: &str, value: u8) -> Result<(), String> {
        if value > 100 {
            return Err(INVALID.into());
        }

        self.call(WPCTL, &["set-volume", target, &format!("{value}%")])
            .map_err(|_| "Could not change the audio level.")?;
        Ok(())
    }

    fn mute(&self, target: &str, value: bool) -> Result<(), String> {
        self.call(WPCTL, &["set-mute", target, if value { "1" } else { "0" }])
            .map_err(|_| "Could not change the mute state.")?;
        Ok(())
    }

    fn devices(&self, input: bool) -> Vec<Value> {
        let kind = if input { "sources" } else { "sinks" };
        let rows: Vec<Value> = self
            .call(PACTL, &["--format=json", "list", kind])
            .ok()
            .and_then(|text| serde_json::from_str(&text).ok())
            .unwrap_or_default();

        rows.iter()
            .filter_map(|row| {

                let id = row["name"].as_str()?;

                if !valid_id(id) || (input && id.ends_with(".monitor")) {
                    return None;
                }

                let name = row["description"].as_str().filter(|s| !s.trim().is_empty()).unwrap_or(id);

                Some(json!({"id":id,"name":name}))

            })
            .collect()
    }

    fn select(&self, input: bool, id: &str) -> Result<(), String> {
        if !valid_id(id) || !self.devices(input).iter().any(|device| device["id"] == id) {
            return Err(CHANGED.into());
        }

        let setter = if input { "set-default-source" } else { "set-default-sink" };

        self.call(PACTL, &[setter, id]).map_err(|_| CHANGED)?;
        Ok(())
    }

    fn profiles(&self) -> (Vec<String>, String) {
        let mut profiles = vec![];
        let mut current = String::new();
        let list = self.call(PROFILES, &["list"]).unwrap_or_default();

        for line in list.lines() {

            let line = line.trim();
            let name = line.trim_start_matches('*').trim().trim_end_matches(':');

            if matches!(name, "power-saver" | "balanced" | "performance") {

                profiles.push(name.into());

                if line.starts_with('*') {
                    current = name.into();
                }

            }

        }

        (profiles, current)
    }

    fn backlight(&self) -> Option<(String, u32)> {
        if !self.installed(BRIGHTNESS) {
            return None;
        }

        entries(&self.root.join("sys/class/backlight")).iter().find_map(|path| {

            let id = path.file_name()?.to_str()?;
            let current = read(&path.join("brightness")).parse::<u32>().ok()?;
            let max = read(&path.join("max_brightness")).parse::<u32>().ok()?;

            if !valid_id(id) || current > max || max == 0 {
                return None;
            }

            Some((id.into(), (100. * current as f64 / max as f64).round() as u32))

        })
    }

    fn supplies(&self) -> (Option<bool>, Vec<PathBuf>) {
        let mut ac = None;
        let mut batteries = Vec::new();

        for path in entries(&self.root.join("sys/class/power_supply")) {

            // Ignore wireless peripherals and absent hot-swappable batteries.
            if read(&path.join("scope")) == "Device" || read(&path.join("present")) == "0" {
                continue;
            }

            match read(&path.join("type")).as_str() {
                "Battery" => batteries.push(path),

                "Mains" | "USB" | "USB_C" | "USB_PD" | "USB_PD_DRP" | "Wireless" => match read(&path.join("online")).as_str() {
                    "1" => ac = Some(true),
                    "0" if ac.is_none() => ac = Some(false),
                    _ => {}
                },

                _ => {}
            }

        }

        (ac, batteries)
    }

    fn supply_status(&self, status: &mut Value) {
        let (ac, batteries) = self.supplies();
        let chassis = read(&self.root.join("sys/class/dmi/id/chassis_type"));

        status["laptop"] = json!(!batteries.is_empty() || matches!(chassis.as_str(), "8" | "9" | "10" | "14" | "30" | "31" | "32"));

        let mut capacities = Vec::new();

        for path in batteries {
            if let Some(level) = battery_percent(&path) {

                capacities.push(level);
                status["battery_status"] = json!(read(&path.join("status")));

            }
        }

        if !capacities.is_empty() {
            status["battery"] = json!(capacities.iter().sum::<u32>() / capacities.len() as u32);
        }

        status["ac"] = json!(ac);
    }

    fn power_source(&self) -> &'static str {
        if !self.desktop {
            return "unknown";
        }

        let (ac, batteries) = self.supplies();

        if ac == Some(true) {
            "external"
        } else if batteries.iter().any(|path| read(&path.join("status")) == "Discharging") {
            "battery"
        } else {
            "unknown"
        }
    }

    fn session(&self) -> Option<String> {
        let session = self.call(LOGIN, &["show-session", "self"]).ok()?;
        let property = |key: &str| session.lines().find_map(|line| line.strip_prefix(key));
        let id = property("Id=")?;

        (property("Type=") == Some("wayland")
            && property("Active=") == Some("yes")
            && property("Remote=") == Some("no")
            && !property("Seat=")?.is_empty()
            && !id.is_empty()
            && id.bytes().all(|b| b.is_ascii_alphanumeric()))
        .then(|| id.into())
    }

    fn allowed(&self, method: &str) -> bool {
        self.installed(SYSTEMCTL)
            && (method != "CanSuspend"
                || self.lock_program().map_or_else(
                    || self.installed(LOCKER),
                    |program| self.lock_status(&program).is_ok_and(|state| state["can_prepare_sleep"] == true),
                ))
            && self
                .call(
                    "/usr/bin/busctl",
                    &[
                        "call",
                        "org.freedesktop.login1",
                        "/org/freedesktop/login1",
                        "org.freedesktop.login1.Manager",
                        method,
                    ],
                )
                .is_ok_and(|out| out.trim() == r#"s "yes""#)
    }

    fn power(&self, action: &str, method: &str, verb: &str) -> Result<Value, String> {
        if self.session().is_none() || !self.allowed(method) {
            return Err(POWER_FAILED.into());
        }

        if verb == "suspend" {

            // The selected locker must acknowledge the compositor lock before
            // we ask logind to suspend. Older players still ship with swaylock.
            let program = self.lock_program();

            let (program, args): (&str, &[&str]) = match &program {
                Some(path) => (path, &["--ready"]),
                None => (LOCKER, &["-f", "-c", "153f40"]),
            };

            (self.command)(program, args, Some(b""), Duration::from_secs(5))
                .map_err(|_| "Could not lock the screen. Sleep was cancelled.")?;

        }

        self.call(SYSTEMCTL, &["--no-ask-password", "--check-inhibitors=yes", verb])
            .map_err(|_| POWER_FAILED)?;
        Ok(json!({"action":action, "success":true}))
    }
}

// Some drivers only export remaining and full energy (µWh) or charge (µAh).
// Always compare like units and use the current full value as the denominator.
fn battery_percent(path: &Path) -> Option<u32> {
    if let Ok(level @ 0..=100) = read(&path.join("capacity")).parse::<u32>() {
        return Some(level);
    }

    ["energy", "charge"].iter().find_map(|unit| {

        let amount = |key| read(&path.join(format!("{unit}_{key}"))).parse::<u64>().ok();
        let now = amount("now")?;
        let full = amount("full")?;

        (full > 0).then(|| (100. * now.min(full) as f64 / full as f64).round() as u32)

    })
}

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 255 && !id.starts_with('-') && id.bytes().all(|b| b.is_ascii_alphanumeric() || b"._:-".contains(&b))
}

fn parse_volume(output: &str) -> Option<(u8, bool)> {
    let value = output.trim().strip_prefix("Volume:")?.trim();
    let muted = value.strip_suffix("[MUTED]");
    let level = muted.unwrap_or(value).trim().parse::<f64>().ok()?;
    let percent = (level * 100.).round().min(100.) as u8;

    (level.is_finite() && level >= 0.).then_some((percent, muted.is_some()))
}

fn read(path: &Path) -> String {
    fs::read_to_string(path).unwrap_or_default().trim().into()
}

fn entries(dir: &Path) -> Vec<PathBuf> {
    let mut paths: Vec<_> = fs::read_dir(dir)
        .into_iter()
        .flatten()
        .filter_map(Result::ok)
        .map(|entry| entry.path())
        .collect();

    paths.sort();
    paths
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;

    const LOCAL: &str = "Id=1\nSeat=seat0\nRemote=no\nType=wayland\nActive=yes\n";

    fn write(root: &Path, path: &str, value: &str) {
        let path = root.join(path.trim_start_matches('/'));

        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, value).unwrap();
    }

    fn fixture() -> tempfile::TempDir {
        let temp = tempfile::tempdir().unwrap();

        for binary in [SYSTEMCTL, LOCKER, BRIGHTNESS] {
            write(temp.path(), binary, "");
        }

        for (path, value) in [
            ("dmi/id/chassis_type", "10"),
            ("backlight/intel_backlight/brightness", "467"),
            ("backlight/intel_backlight/max_brightness", "1000"),
            ("power_supply/AC0/type", "Mains"),
            ("power_supply/AC0/online", "1"),
            ("power_supply/mouse/type", "Battery"),
            ("power_supply/mouse/scope", "Device"),
            ("power_supply/mouse/capacity", "99"),
        ] {
            write(temp.path(), &format!("sys/class/{path}"), value);
        }

        temp
    }

    fn mock(program: &str, args: &[&str], stdin: Option<&[u8]>, _: Duration) -> Result<String, String> {
        assert_eq!(stdin.is_some(), program == LOCKER);

        Ok(match (program, args) {
            (WPCTL, ["get-volume", SINK]) => "Volume: 0.44 [MUTED]\n",
            (WPCTL, ["get-volume", SOURCE]) => "Volume: 0.30\n",
            (PACTL, ["--format=json", "list", "sinks"]) => r#"[{"name":"out","description":"Speaker"}]"#,
            (PACTL, ["--format=json", "list", "sources"]) => r#"[{"name":"out.monitor"},{"name":"in","description":"Mic"}]"#,
            (PACTL, ["get-default-source"]) => "in\n",
            (PACTL, ["get-default-sink"]) => "out\n",
            (PROFILES, ["list"]) => "* balanced:\n    CpuDriver: foo\n  power-saver:\n",
            (LOGIN, ["show-session", "self"]) => LOCAL,
            ("/usr/bin/busctl", [.., "CanSuspend" | "CanReboot" | "CanPowerOff"]) => "s \"yes\"\n",
            _ => panic!("Unexpected command {program} {args:?}"),
        }
        .into())
    }

    #[test]
    fn polls_defaults_and_sysfs_only_and_recognizes_laptop_without_battery() {
        let temp = fixture();

        let controls = Controls {
            root: temp.path(),
            desktop: true,
            command: &|p, a, i, t| {

                assert_eq!(p, WPCTL);

                mock(p, a, i, t)

            },
        };

        let summary = controls.execute(&json!({"action":"summary"})).unwrap();

        assert_eq!(
            summary,
            json!({"available":true,"message":"", "volume":44,"muted":true,
            "mic_volume":30,"mic_muted":false,"brightness":47,"laptop":true,
            "battery":-1,"battery_status":"","ac":true})
        );

        for (path, value) in [
            ("AC0/online", "0"),
            ("BAT0/type", "Battery"),
            ("BAT0/capacity", "45"),
            ("BAT0/status", "Discharging"),
        ] {
            write(temp.path(), &format!("sys/class/power_supply/{path}"), value);
        }

        let summary = controls.status(false);

        assert_eq!(summary["battery"], 45);
        assert_eq!(summary["battery_status"], "Discharging");
        assert_eq!(summary["ac"], false);

        let battery = temp.path().join("sys/class/power_supply/BAT0");

        write(&battery, "capacity", "");
        write(&battery, "energy_now", "38100");
        write(&battery, "energy_full", "50000");

        assert_eq!(controls.status(false)["battery"], 76);

        write(&battery, "energy_full", "0");
        write(&battery, "charge_now", "300");
        write(&battery, "charge_full", "3000");

        assert_eq!(controls.status(false)["battery"], 10);

        write(&battery, "present", "0");

        let removed = controls.status(false);

        assert_eq!(removed["battery"], -1);
        assert_eq!(removed["battery_status"], "");
    }

    #[test]
    fn power_source_tracks_laptop_plugging_without_capacity_or_subprocesses() {
        let temp = fixture();

        let controls = Controls {
            root: temp.path(),
            desktop: true,
            command: &|_, _, _, _| panic!("Power source query invoked a subprocess"),
        };

        let source = || controls.execute(&json!({"action":"power_source"})).unwrap();

        let set_supply = |entry, value| {
            write(temp.path(), &format!("sys/class/power_supply/{entry}"), value);
        };

        set_supply("BAT0/type", "Battery");
        set_supply("BAT0/status", "Discharging");

        assert_eq!(source(), json!({"source":"external"}));

        set_supply("AC0/online", "0");

        assert_eq!(source(), json!({"source":"battery"}));

        set_supply("AC0/online", "");

        assert_eq!(source(), json!({"source":"battery"}));

        set_supply("usb-c/type", "USB_PD");
        set_supply("usb-c/online", "1");

        assert_eq!(source(), json!({"source":"external"}));

        set_supply("usb-c/scope", "Device");

        assert_eq!(source(), json!({"source":"battery"}));

        set_supply("BAT0/status", "Not charging");

        assert_eq!(source(), json!({"source":"unknown"}));
    }

    #[test]
    fn power_source_ignores_peripheral_and_absent_batteries_and_nonlocal_sessions() {
        let temp = fixture();

        let mut controls = Controls {
            root: temp.path(),
            desktop: true,
            command: &|_, _, _, _| panic!("Power source query invoked a subprocess"),
        };

        let request = json!({"action":"power_source"});

        for (entry, value) in [
            ("AC0/online", "0"),
            ("mouse/status", "Discharging"),
            ("BAT0/type", "Battery"),
            ("BAT0/status", "Discharging"),
            ("BAT0/present", "0"),
        ] {
            write(temp.path(), &format!("sys/class/power_supply/{entry}"), value);
        }

        assert_eq!(controls.execute(&request).unwrap(), json!({"source":"unknown"}));

        write(temp.path(), "sys/class/power_supply/BAT0/present", "1");

        assert_eq!(controls.execute(&request).unwrap(), json!({"source":"battery"}));

        controls.desktop = false;

        assert_eq!(controls.execute(&request).unwrap(), json!({"source":"unknown"}));
    }

    #[test]
    fn discovers_and_revalidates_defaults_devices_profiles_and_permissions() {
        let temp = fixture();

        let controls = Controls {
            root: temp.path(),
            desktop: true,
            command: &mock,
        };

        let status = controls.execute(&json!({"action":"status"})).unwrap();

        assert_eq!(status["input"], "in");
        assert_eq!(status["inputs"], json!([{"id":"in","name":"Mic"}]));
        assert_eq!(status["output"], "out");
        assert_eq!(status["outputs"], json!([{"id":"out","name":"Speaker"}]));
        assert_eq!(status["profile"], "balanced");
        assert_eq!(status["profiles"], json!(["balanced", "power-saver"]));

        for flag in ["can_lock", "can_suspend", "can_restart", "can_shutdown"] {
            assert_eq!(status[flag], true);
        }

        for (action, value) in [("input", "out.monitor"), ("output", "in"), ("profile", "performance")] {
            assert!(controls.execute(&json!({"action":action,"value":value})).is_err());
        }
    }

    #[test]
    fn missing_services_leave_independent_hardware_status_intact() {
        let temp = fixture();

        let controls = Controls {
            root: temp.path(),
            desktop: true,
            command: &|_, _, _, _| Err("Offline".into()),
        };

        let status = controls.status(true);

        assert_eq!(status["volume"], -1);
        assert_eq!(status["mic_volume"], -1);
        assert_eq!(status["outputs"], json!([]));
        assert_eq!(status["profiles"], json!([]));
        assert_eq!(status["can_restart"], false);
        assert_eq!(status["brightness"], 47);
        assert_eq!(status["ac"], true);
        assert_eq!(parse_volume("Volume: 1.25"), Some((100, false)));
        assert_eq!(parse_volume("Volume: NaN [MUTED]"), None);
    }

    #[test]
    fn writes_only_the_requested_control_and_refreshes_actual_values() {
        let temp = fixture();

        for (action, value, binary, expected) in [
            ("volume", json!(24), WPCTL, "set-volume @DEFAULT_AUDIO_SINK@ 24%"),
            ("mic_volume", json!(35), WPCTL, "set-volume @DEFAULT_AUDIO_SOURCE@ 35%"),
            ("mute", json!(false), WPCTL, "set-mute @DEFAULT_AUDIO_SINK@ 0"),
            ("mic_mute", json!(true), WPCTL, "set-mute @DEFAULT_AUDIO_SOURCE@ 1"),
            (
                "brightness",
                json!(1),
                BRIGHTNESS,
                "-c backlight -d intel_backlight --min-value=1 set 1%",
            ),
            ("profile", json!("power-saver"), PROFILES, "set power-saver"),
            ("output", json!("out"), PACTL, "set-default-sink out"),
            ("input", json!("in"), PACTL, "set-default-source in"),
        ] {

            let wrote = std::cell::Cell::new(false);
            let args: Vec<_> = expected.split_whitespace().collect();

            let controls = Controls {
                root: temp.path(),
                desktop: true,
                command: &|p, a, i, t| {
                    if p == binary && a == args && !wrote.replace(true) {
                        Ok(String::new())
                    } else {
                        mock(p, a, i, t)
                    }
                },
            };

            let status = controls.execute(&json!({"action":action,"value":value})).unwrap();

            assert!(wrote.get());

            assert_eq!(status["volume"], 44);
            assert_eq!(status.get("profiles").is_some(), matches!(binary, PROFILES | PACTL));

        }
    }

    #[test]
    fn rejects_invalid_requests_and_unsupported_desktops_without_commands() {
        let mut controls = Controls {
            root: Path::new("/"),
            desktop: true,
            command: &|_, _, _, _| panic!(),
        };

        for args in [
            json!({"action":"volume","value":101}),
            json!({"action":"mic_volume","value":-1}),
            json!({"action":"brightness","value":0}),
            json!({"action":"mute","value":"toggle"}),
            json!({"action":"input","value":"-h"}),
            json!({"action":"output","value":"x;echo bad"}),
            json!({"action":"lock","session":"other"}),
            json!({"action":"suspend"}),
            json!({"action":"suspend","confirmed":true,"force":true}),
            json!({"action":"restart"}),
            json!({"action":"shutdown","confirmed":false}),
            json!({"action":"reboot","confirmed":true}),
        ] {
            assert!(controls.execute(&args).is_err());
        }

        controls.desktop = false;

        let status = controls.status(true);

        assert_eq!(status["available"], false);
        assert_eq!(status["can_lock"], false);
        assert_eq!(status["can_suspend"], false);

        assert!(controls.execute(&json!({"action":"restart","confirmed":true})).is_err());
        assert!(controls.execute(&json!({"action":"volume","value":50})).is_err());
    }

    #[test]
    fn requires_active_local_session_permission_and_successful_lock_before_sleep() {
        let temp = fixture();
        let suspend = json!({"action":"suspend","confirmed":true});

        for invalid in ["Remote=yes", "Active=no", "Type=tty", "Seat=", "Id=-H"] {

            let controls = Controls {
                root: temp.path(),
                desktop: true,
                command: &|p, a, _, _| {

                    assert_eq!((p, a), (LOGIN, &["show-session", "self"][..]));

                    Ok(format!("{invalid}\n{LOCAL}"))

                },
            };

            assert!(controls.execute(&suspend).is_err());

        }

        for failing in ["/usr/bin/busctl", LOCKER] {

            let controls = Controls {
                root: temp.path(),
                desktop: true,
                command: &|p, a, i, t| {
                    if p == failing {
                        Err("Unavailable".into())
                    } else {
                        mock(p, a, i, t)
                    }
                },
            };

            assert!(controls.execute(&suspend).is_err());

        }
    }

    #[test]
    fn session_commands_target_only_the_caller_and_respect_inhibitors() {
        let temp = fixture();
        let writes = RefCell::new(vec![]);

        let controls = Controls {
            root: temp.path(),
            desktop: true,
            command: &|p, a, i, t| {
                if p == SYSTEMCTL || p == LOCKER || (p == LOGIN && a[0] == "lock-session") {

                    assert_eq!(i.is_some(), p == LOCKER);

                    writes.borrow_mut().push(format!("{p} {}", a.join(" ")));
                    Ok(String::new())

                } else {
                    mock(p, a, i, t)
                }
            },
        };

        for args in [
            json!({"action":"lock"}),
            json!({"action":"suspend","confirmed":true}),
            json!({"action":"restart","confirmed":true}),
            json!({"action":"shutdown","confirmed":true}),
        ] {
            assert_eq!(controls.execute(&args).unwrap()["success"], true);
        }

        assert_eq!(
            *writes.borrow(),
            [
                "/usr/bin/loginctl lock-session 1",
                "/usr/bin/swaylock -f -c 153f40",
                "/usr/bin/systemctl --no-ask-password --check-inhibitors=yes suspend",
                "/usr/bin/systemctl --no-ask-password --check-inhibitors=yes reboot",
                "/usr/bin/systemctl --no-ask-password --check-inhibitors=yes poweroff",
            ]
        );
    }
}

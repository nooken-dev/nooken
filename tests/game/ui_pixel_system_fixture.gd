extends RefCounted
## Fictional desktop settings for the native audit and the offline guide.
## Every write is session-local. This transport never calls the host.

const READS := {
    "controls":["status", "summary"], "tray":["status"],
    "clock":["status", "zones"], "accounts":["status"],
}
const TRAY_ID := "sample-sync"
const TRAY_ENTRY := "pause-sync"
const BYTES_PER_MIB := 1024 * 1024
const MEMORY_USED_MIB := [1536, 1664, 1792, 1664, 1600, 1728]
const CONTROL_DEFAULTS := {
    "available":true, "volume":65, "muted":false, "mic_volume":60, "mic_muted":false,
    "output":"speakers", "outputs":[{"id":"speakers", "name":"Speakers"},
        {"id":"headphones", "name":"Cove headphones"}, {"id":"hdmi", "name":"HDMI"}],
    "input":"microphone", "inputs":[{"id":"microphone", "name":"Built-in microphone"},
        {"id":"headset", "name":"Headset"}],
    "brightness":78, "battery":82, "battery_status":"Discharging", "ac":false, "laptop":true,
    "profiles":["power-saver", "balanced", "performance"], "profile":"balanced",
    "lock_screen":{"provider":"system", "providers":["system","puffin-bay","omarchy","swaylock","custom"]},
    "can_lock":true, "can_suspend":true, "can_restart":true, "can_shutdown":true,
}
const CLOCK_DEFAULTS := {"timezone":"Asia/Shanghai", "can_ntp":true, "ntp":true, "synchronized":true}
# Fixed offsets in minutes for this sample, independent of the browser's zone database.
const ZONE_MINUTES := {
    "Africa/Abidjan":0, "Africa/Accra":0, "Africa/Addis_Ababa":180, "Africa/Algiers":60,
    "Africa/Asmara":180, "Africa/Bamako":0, "Africa/Bangui":60, "Africa/Banjul":0,
    "Africa/Bissau":0, "Africa/Blantyre":120, "Africa/Johannesburg":120,
    "America/Los_Angeles":-480, "America/New_York":-300, "Asia/Shanghai":480,
    "Asia/Tokyo":540, "Europe/London":0, "Pacific/Auckland":780,
}
const ACCOUNTS := {"available":true, "users":[
    {"uid":1000, "username":"sample-user", "full_name":"Sample account", "current":true, "admin":true},
    {"uid":1001, "username":"sample-guest", "full_name":"Guest account", "current":false, "admin":false},
]}

var _controls: Dictionary
var _clock: Dictionary
var _utc_seconds: int
var _paused := false
var _vitals_started_at := -1


func _init() -> void:
    reset()


func reset() -> void:
    _controls = CONTROL_DEFAULTS.duplicate(true)
    _clock = CLOCK_DEFAULTS.duplicate()
    _utc_seconds = Time.get_unix_time_from_datetime_string("2026-12-20T02:30:00")
    _paused = false
    stop_system_vitals()


func local_datetime() -> Dictionary:
    return Time.get_datetime_dict_from_unix_time(_utc_seconds + int(ZONE_MINUTES[_clock.timezone]) * 60)


func system_vitals() -> String:
    var now := Time.get_ticks_msec()
    if _vitals_started_at < 0: _vitals_started_at = now
    var second := floori(float(now - _vitals_started_at) / 1000.)
    var used_mib: int = MEMORY_USED_MIB[second % MEMORY_USED_MIB.size()]
    return JSON.stringify({
        "serial":second + 1,
        "system":"Sample",
        "memory_total_bytes":8192 * BYTES_PER_MIB,
        "memory_available_bytes":(8192 - used_mib) * BYTES_PER_MIB,
        "disk_total_bytes":32768 * BYTES_PER_MIB,
        "disk_available_bytes":30720 * BYTES_PER_MIB,
    })


func stop_system_vitals() -> void:
    _vitals_started_at = -1


func respond(job: String, args: Dictionary) -> Dictionary:
    var action: String = args.get("action", "")
    match job:
        "controls": return _control_action(action, args)
        "clock": return _clock_action(action, args.get("value"))
        "tray": return _tray_action(action, args)
        "accounts":
            if action == "status": return ACCOUNTS.duplicate(true)
    return {"error":"This action requires the native computer."}


func _control_action(action: String, args: Dictionary) -> Dictionary:
    var value: Variant = args.get("value")
    match action:
        "status", "summary": pass
        "volume", "mic_volume", "brightness":
            if not (value is int or value is float): return {"error":"Choose a valid level."}
            _controls[action] = clampi(int(value), 1 if action == "brightness" else 0, 100)
        "mute", "mic_mute":
            if not value is bool: return {"error":"Choose a valid mute state."}
            _controls[action + "d"] = value
        "output", "input":
            if not _controls[action + "s"].any(func(device: Dictionary) -> bool: return device.id == value):
                return {"error":"Choose a sample device."}
            _controls[action] = value
        "profile":
            if value not in _controls.profiles: return {"error":"Choose a sample power profile."}
            _controls.profile = value
        "lock", "suspend", "restart", "shutdown":
            if action != "lock" and args.get("confirmed") != true:
                return {"error":"Confirm the session action first."}
            return {"success":true, "action":action}
        _: return {"error":"This action requires the native computer."}
    return _controls.duplicate(true)


func _clock_action(action: String, value: Variant) -> Dictionary:
    match action:
        "status": pass
        "zones": return {"zones":ZONE_MINUTES.keys()}
        "timezone":
            if not ZONE_MINUTES.has(value): return {"error":"Choose a sample time zone."}
            _clock.timezone = value
        "ntp":
            if not value is bool: return {"error":"Choose automatic or manual time."}
            _clock.ntp = value
            _clock.synchronized = value
        "time":
            if _clock.ntp: return {"error":"Turn off automatic time before setting the clock."}
            var valid := RegEx.create_from_string("^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01]) ([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$")
            var error := {"error":"Enter a valid date from 1970 and a 24-hour time."}
            if not value is String or not valid.search(value) or int(value.left(4)) < 1970: return error
            # Start on day one so an impossible day reaches the normal form error.
            var first_day := Time.get_unix_time_from_datetime_string(value.left(8) + "01T" + value.right(8))
            var local := first_day + (int(value.substr(8, 2)) - 1) * 86400
            if Time.get_datetime_string_from_unix_time(local, true) != value: return error
            _utc_seconds = local - int(ZONE_MINUTES[_clock.timezone]) * 60
        _: return {"error":"This action requires the native computer."}
    return _clock.duplicate()


func _tray_action(action: String, args: Dictionary) -> Dictionary:
    if action == "status":
        return {"watcher":true, "items":[
            {"id":TRAY_ID, "title":"Harbor Sync", "icon":"", "status":"Active", "menu":true},
        ]}
    if args.get("id") != TRAY_ID: return {"error":"Choose the sample tray app."}
    match action:
        "context", "secondary":
            return {"ok":true, "menu":[
                {"id":TRAY_ENTRY, "title":"Resume sync" if _paused else "Pause sync", "enabled":true},
            ]}
        "activate": return {"ok":true}
        "menu":
            if args.get("entry") != TRAY_ENTRY: return {"error":"Choose a sample tray action."}
            _paused = not _paused
            return {"ok":true}
    return {"error":"This action requires the native computer."}

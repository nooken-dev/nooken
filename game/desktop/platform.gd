extends RefCounted
## App ownership is independent of the OS presenting the game.

static func trial_notice() -> String:
    return L10n.text("Apps need the Linux edition")


static func trial() -> bool:
    return bool(ProjectSettings.get_setting("application/config/nooken_trial", false))


## Only the portable launcher discards its temporary profile on exit.
static func portable_trial() -> bool:
    return OS.get_environment("NOOKEN_PORTABLE_TRIAL") == "1"


static func hosted() -> bool:
    return OS.get_name() == "Windows" and ClassDB.class_exists("NookenLink")

static func wayland() -> bool:
    return OS.get_name() == "Linux" or hosted()

static func computer_settings() -> bool:
    return OS.get_name() == "Windows" or (OS.get_name() == "Linux"
        and OS.get_environment("NOOKEN_WSLG") != "1"
        and not OS.has_environment("WSL_DISTRO_NAME")
        and not OS.has_environment("WSL_INTEROP"))

static func profile() -> String:
    if hosted():
        return OS.get_environment("NOOKEN_USERDIR").replace("\\","/")
    return OS.get_user_data_dir()


static func host_path(path: String) -> String:
    if not hosted(): return path
    if path.begins_with("/mnt/") and path.length() >= 7 and path[6] == "/" and path[5] in "abcdefghijklmnopqrstuvwxyz":
        return path[5].to_upper()+":"+path.substr(6)
    if path.begins_with("/") and not path.begins_with("//"):
        return "//wsl.localhost/" + OS.get_environment("NOOKEN_DISTRO") + path
    return path


## A diagnostic boot creates its folder after the loading screen. Do not
## consult a player’s save while waiting for that isolated profile.
static func diagnostic_profile(qa_path: String) -> bool:
    var args := OS.get_cmdline_user_args()
    return qa_path.is_empty() and ("--verify-island" in args or (OS.get_name()=="macOS" and "--verify-mac-window" in args))

static func session_folder(qa_path: String, session_profile := "") -> String:
    if session_profile: return session_profile
    if qa_path: return qa_path
    return "" if diagnostic_profile(qa_path) else profile()

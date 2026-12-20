extends RefCounted
## App ownership is independent of the OS presenting the game.
static func hosted() -> bool:
    return OS.get_name() == "Windows" and ClassDB.class_exists("PuffinLink")

static func wayland() -> bool:
    return OS.get_name() == "Linux" or hosted()

static func profile() -> String:
    if hosted():
        return OS.get_environment("PUFFIN_USERDIR").replace("\\","/")
    return OS.get_user_data_dir()

## A diagnostic boot creates its folder after the loading screen. Do not
## consult a player’s save while waiting for that isolated profile.
static func diagnostic_profile(qa_path: String) -> bool:
    var args := OS.get_cmdline_user_args()
    return qa_path.is_empty() and ("--verify-island" in args or (OS.get_name()=="macOS" and "--verify-mac-window" in args))

static func session_folder(qa_path: String, session_profile := "") -> String:
    if session_profile: return session_profile
    if qa_path: return qa_path
    return "" if diagnostic_profile(qa_path) else profile()

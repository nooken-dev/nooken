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

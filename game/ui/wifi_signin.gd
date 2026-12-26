extends Node
## Notices Wi-Fi networks that show a sign-in page before the internet works
## (hotels, cafés, offices). The system's internet check reports these as
## `portal`. The player signs in themselves in their own browser: never type,
## read or store a portal password or any other sign-in detail here.
signal changed(needed: bool)

const U := preload("res://ui/paint.gd")
const Config = U.Config
const SECTION := "ui.wifi_signin"
## A plain-http page that never redirects by itself, so the network's own
## redirect lands on its sign-in page. HTTPS would hide that redirect.
const PROBE := "http://neverssl.com"
const TITLE := "This Wi-Fi needs you to sign in"

var app
## Sends one bridge job. Only Linux islands outside QA can read the host check.
## Tests install a fake transport instead.
var request: Callable
## Opens a URL in the player's browser. Tests replace it.
var opener: Callable
## True while the current network is waiting for the player to sign in.
var needed := false
var connectivity := "unknown"
var _profile := ""
var _hidden := false
var _pending := false
var _check_again := false
var _wait := 0.
var _notice: PanelContainer


func setup(controller, parent: Control) -> void:
    app = controller
    opener = _open_browser
    if not app.service.qa and OS.get_name() == "Linux" and OS.get_environment("PUFFIN_WSLG") != "1":
        request = app.service.request
    _build(parent)


func _process(delta: float) -> void:
    if _pending or not request.is_valid(): return
    _wait -= delta
    if _wait <= 0.: check()


## Reads the system's internet check now, for example right after joining.
func check() -> void:
    if not request.is_valid(): return
    if _pending:
        _check_again = true
        return
    _pending = true
    _wait = Config.number(SECTION, "poll_seconds", 10., 2., 300.)
    request.call("wifi", {"action":"connectivity"}, _received)


func _received(result: Dictionary) -> void:
    _pending = false
    observe(str(result.get("connectivity", "unknown")), str(result.get("profile", _profile)))
    if _check_again:
        _check_again = false
        check()


## A portal state asks the player to sign in. A failed read keeps the notice
## while the same Wi-Fi profile is active.
func observe(state: String, profile: String) -> void:
    var switched := profile != _profile
    if not switched and state not in ["full", "limited", "portal", "none"]: return
    _profile = profile
    connectivity = state
    var portal := state == "portal"
    if portal == needed and not switched: return
    needed = portal
    _hidden = false
    _refresh()
    # The HUD notice is on the island. A toast also reaches the desktop.
    if needed and app.has_method("toast"): app.toast(TITLE + ".", "wifi")
    changed.emit(needed)


## Opens the sign-in probe in the player's browser.
func sign_in() -> void:
    var url := Config.text(SECTION, "signin_url", PROBE)
    if not url.begins_with("http://"): url = PROBE
    opener.call(url)


func hide_notice() -> void:
    _hidden = true
    _refresh()


func _open_browser(url: String) -> void:
    var workspace = app.monitors.workspace
    if workspace and workspace.open_web(workspace.launch_owner(), PackedStringArray([url]), false): return
    if OS.shell_open(url) != OK:
        app.toast(L10n.text("Open %s in your browser to sign in.") % url, "help")


func _build(parent: Control) -> void:
    _notice = U.sheet(parent, U.DARK, U.R_GROUP, U.LG, U.SM)
    _notice.name = "WifiSignInNotice"
    var row := U.row(_notice, U.GAP)
    U.glyph(row, "wifi", U.ICON_MD, U.MINT)
    U.txt(row, TITLE, U.BODY, U.PAPER, U.HEAVY).name = "WifiSignInTitle"
    var open := U.button(row, L10n.text("Open sign-in page"), sign_in, U.MINT, U.PINE, "launch", U.TOOL)
    open.name = "WifiSignIn"
    open.accessibility_name = L10n.text("Open the Wi-Fi sign-in page in your browser")
    U.round_btn(row, "close", L10n.text("Hide until the next sign-in"), hide_notice, U.TOOL, U.CLEAR, U.PAPER).name = "WifiSignInHide"
    _notice.visible = false


func _refresh() -> void:
    if not is_instance_valid(_notice): return
    _notice.visible = needed and not _hidden
    if _notice.visible: place.call_deferred()


## Centres the notice under a top dock and any top pockets. The HUD calls
## this again whenever those move.
func place() -> void:
    if not is_instance_valid(_notice) or not _notice.visible: return
    var hud := get_parent()
    var top := U.px(U.XL)
    if hud.has_method("dock_clearance") and not hud.bottom_dock_visible():
        top += hud.dock_clearance()
    if hud.has_method("pockets_on_top") and hud.pockets_on_top():
        var pockets: Rect2 = hud.pockets_rect()
        if pockets.has_area(): top = maxf(top, pockets.end.y + U.px(U.MD))
    U.anchor(_notice, Control.PRESET_CENTER_TOP, Vector2.ZERO, Vector2(0, top))

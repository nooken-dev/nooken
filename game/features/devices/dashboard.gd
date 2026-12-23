extends Node
## Keep saved dashboard bookmarks available to existing islands.
const U := preload("res://ui/paint.gd")
const Links := preload("res://features/devices/links.gd")
const LCD := preload("res://features/devices/display.gdshader")

var app
var links: Links


func source() -> Dictionary:
    return {"group": "hubs", "type": "dashboard", "address_field": "url",
        "address_error": L10n.text("Use http:// or https:// with no login, query or fragment."),
        "validate": Links.dashboard, "title": L10n.text("Web dashboards"), "label": L10n.text("console"),
        "link_title": L10n.text("Link a network console"), "edit": L10n.text("Edit dashboard"), "subtitle": L10n.text("Web dashboard"),
        "unlinked_title": L10n.text("No dashboard linked"), "unlinked_note": L10n.text("Choose a saved dashboard for this console."),
        "empty_note": L10n.text("This island has no saved dashboards."), "picker": L10n.text("Saved dashboard"), "link": L10n.text("Link dashboard"),
        "form_note": L10n.text("Use a dashboard link without login details or tokens. Sign in through the island browser."),
        "example_name": L10n.text("Home server"), "address_label": L10n.text("Dashboard URL"),
        "example_address": "https://device.local/dashboard", "address_length": 1024,
        "icon": "link", "palette": ""}


func summary(record: Dictionary) -> Array:
    return ["Linked" if links.attached(record.id) else "Dashboard", U.SOFT]


func header(_parent: Control, _id: String) -> void:
    pass


func draw(parent: Control, record: Dictionary) -> void:
    var panel := U.sheet(parent, &"devices.pale", U.R_GROUP, U.XXL, U.XL)
    var box := U.col(panel, U.GAP, BoxContainer.ALIGNMENT_CENTER)
    U.texture(box, U.Art.icon("hub"), 177).size_flags_horizontal = U.MID
    var address := Links.dashboard(record.url)
    var label := U.trim(U.txt(box, address if address else L10n.text("Edit this address before opening it."), U.BODY, U.DARK, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))
    label.mouse_filter = Control.MOUSE_FILTER_PASS
    label.tooltip_text = address
    var button := U.button(box, L10n.text("Open dashboard"), app.open.bind("browser", {"url": address}), U.PINE, U.WHITE, "browser", U.LARGE)
    button.disabled = address.is_empty()
    button.size_flags_horizontal = U.MID
    U.txt(parent, L10n.text("Opens in your current work corner’s browser."), U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)


func update_prop(node: Node3D, id: String, _animate: bool) -> void:
    var linked := not links.entry(id).is_empty()
    if node.get_meta("paired", -1) == int(linked): return
    node.set_meta("paired", int(linked))
    var tint := Color("5cf0bd")
    var indicator := node.get_node("Indicator") as MeshInstance3D
    var led := StandardMaterial3D.new()
    led.albedo_color = tint if linked else Color("668783")
    led.emission_enabled = linked
    led.emission = tint
    led.emission_energy_multiplier = 1.35
    indicator.material_override = led
    var screen := node.get_node("Screen") as MeshInstance3D
    if linked:
        var material := ShaderMaterial.new()
        material.shader = LCD
        material.set_shader_parameter("status", 6)
        material.set_shader_parameter("accent", tint)
        screen.material_override = material
    else:
        screen.material_override = null

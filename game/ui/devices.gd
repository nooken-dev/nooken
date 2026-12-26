extends Node
## Shared device directory. Providers own their network, UI, and props.
const BarsKit := preload("res://ui/bars/kit.gd")
const U = preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")
const DeviceBook := preload("res://ui/device_book.gd")
const Directory := preload("res://ui/menu_directory.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Links = preload("res://features/devices/links.gd")
const Dashboard = preload("res://features/devices/dashboard.gd")

var app
var ui
var db
var links := Links.new()
var providers: Dictionary[String, Node] = {}
var selected := ""
var context := ""
var cards: Dictionary = {}
var details: VBoxContainer
var live: VBoxContainer
var _directory: Directory
var _book: DeviceBook
var _keep_device: Button

func setup(controller) -> void:
    app = controller
    ui = app.ui
    db = app.db
    app.pages.merge({"devices": devices, "device_detail": device_detail, "device_edit": edit, "device_link": choose_prop})
    links.setup(db)
    var dashboard := Dashboard.new()
    add_child(dashboard)
    dashboard.app = app
    dashboard.links = links
    register_provider("hub", dashboard)
    app.stage.regenerated.connect(_world)

func register_provider(kind: String, provider: Node) -> void:
    providers[kind] = provider
    links.register(kind, provider.source())
    _world()

func unregister_provider(kind: String, redraw: bool) -> void:
    if redraw and app.mode in ["device_edit", "device_link"] and app.args.get("kind") == kind:
        app.back()
    providers.erase(kind)
    links.unregister(kind)
    for index in range(app.trail.size() - 1, -1, -1):
        var step: Array = app.trail[index]
        if step[0] in ["device_edit", "device_link"] and step[1].get("kind") == kind: app.trail.remove_at(index)
    if redraw and app.initialized and app.mode == "devices": app.redraw()
    if redraw and app.mode == "device_detail" and not handles(app.args.get("id", "")): app.back()

func handles(id: String) -> bool:
    return not links.prop_kind(id).is_empty()

func _world(only := "") -> void:
    for id: String in app.stage.nodes:
        var kind := links.prop_kind(id)
        if not kind: continue
        var uid := links.linked(id)
        if only and uid != only: continue
        providers[kind].update_prop(app.stage.nodes[id], uid, not only.is_empty())

func provider_updated(uid: String) -> void:
    _world(uid)
    if app.mode != "devices": return
    _update_rows()

func _paint(kind: String, role: StringName) -> StringName:
    return U.scoped(links.sources.get(kind, {}).get("palette", ""), role)

func _pair(kind:String):
    var here:=context if links.prop_kind(context)==kind else ""
    app.open("device_edit",{"kind":kind,"prop":here})

func devices(params: Dictionary) -> void:
    _build_directory(params, false)
    for kind: String in links.kinds:
        var source := links.sources[kind]
        if not source.has("pair"): continue
        if not _book.actions: _book.add_actions()
        U.button(_book.actions, source.pair, _pair.bind(kind), U.FACE, U.INK, "plus")
    _show()


func device_detail(params: Dictionary) -> void:
    context = params.get("id", "")
    var kind := links.prop_kind(context)
    if not kind:
        app.back.call_deferred()
        return
    selected = links.linked(context)
    var record := links.entry(selected) if links.kind_for(selected) == kind else {}
    var height := _detail_height() if record else U.px(U.BOOK_HEIGHT) / 2
    details = ui.window(record.get("name", db.title(context)), U.px(U.BOOK_WIDTH), height,
        links.sources[kind].subtitle)
    details.name = "StandaloneDevice"
    live = null
    if record:
        _readout(details, record, kind)
    else:
        _unlinked(_scrolled_body(details), kind)


func _detail_height() -> int:
    # Keep the title and navigation fixed while opening a device's forms.
    return U.px(U.BOOK_HEIGHT) - U.px(U.TILE_MD)


func _scrolled_body(parent: Control) -> VBoxContainer:
    var contents := U.col(U.scroll(parent), U.MD)
    U.stretch(contents)
    return contents


func _unlinked(parent: Control, kind: String) -> void:
    var source := links.sources[kind]
    var records := links.items(kind)
    var card := U.col(U.sheet(parent, U.WHITE, U.R_CARD, U.MD, U.MD), U.MD)
    var intro := U.row(card, U.MD)
    U.texture(intro, U.Art.icon(kind), U.EMBLEM)
    var copy := U.col(intro, U.XS, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(copy)
    U.wrap(U.txt(copy, source.unlinked_title, U.HEADING, U.INK))
    U.wrap(U.txt(copy, source.unlinked_note if records else source.empty_note, U.SMALL, U.SOFT, U.REGULAR))
    var picker: OptionButton
    if records:
        var field := U.col(card, U.XS)
        U.txt(field, source.picker, U.SMALL, U.INK, U.HEAVY)
        picker = U.dropdown(field, source.picker)
        for record: Dictionary in records: picker.add_item(record.name)
    var actions := Layout.flow(card)
    if picker:
        U.button(actions, source.link, func(): _attach(context, records[picker.selected].id), U.ACTIVE, U.ACTIVE_INK, "link")
    if source.has("pair"):
        U.button(actions, source.pair, _pair.bind(kind), U.FACE if records else U.ACTIVE,
            U.INK if records else U.ACTIVE_INK, "plus")


func _build_directory(params: Dictionary, editing: bool) -> void:
    context = params.get("id", "")
    _book = DeviceBook.new()
    _book.build(app, params, editing)
    details = _book.details
    live = null
    _directory = Directory.new()
    _directory.setup(_book.body, L10n.text("Find a device"), params)
    _directory.scroll.name = "DeviceDirectory"
    cards.clear()
    for kind: String in links.kinds:
        for record in links.items(kind):
            _row(record.id, record.name, "", U.Art.icon(kind), kind, links.sources[kind].title)
    app.plugins.call_hook(&"devices_header", [self])
    _directory.finish()
    var wanted := links.prop_kind(context)
    selected = params.get("device", links.linked(context))
    if not params.has("detail_open"): params.detail_open = cards.has(selected)
    if not cards.has(selected):
        selected = ""
        for uid: String in cards:
            if not wanted or cards[uid].kind == wanted:
                selected = uid
                break
    params.device = selected
    if editing: _update_rows()
    _book.arrange()
    var list := _directory.scroll
    # Remember the list independently of each provider's own scroll area.
    var offset: int = params.get("device_offset", 0)
    list.get_v_scroll_bar().value_changed.connect(func(value: float): params.device_offset = int(value))
    if offset: list.set_deferred(&"scroll_vertical", offset)
    elif selected: list.ensure_control_visible.call_deferred(cards[selected].tile)


func plugin_device(id: String, title: String, summary: String, badge: String, kind := "") -> Button:
    var uid := "plugin:" + id
    var tile := _row(uid, title, summary, ui.badge(badge), kind, id)
    cards[uid].plugin = id
    return tile


func _row(uid: String, title: String, summary: String, art: Texture2D, kind: String, keywords: String) -> Button:
    var tile := _directory.entry(title, summary, art, _select.bind(uid), keywords)
    cards[uid] = {"tile":tile, "title":tile.get_node("Line/Text/Title"),
        "caption":tile.get_node("Line/Text/Summary"), "arrow":tile.get_node("Line/Arrow"), "kind":kind, "art":art}
    return tile


func _select(uid: String) -> void:
    if app.mode != "devices":
        var directory: Dictionary = app.trail.back()[1]
        directory.device = uid
        directory.detail_open = true
        app.back()
        return
    if selected != uid:
        selected = uid
        app.args.device = uid
        _show()
    _book.reveal()


func close_details() -> bool:
    if not is_instance_valid(_book) or not _book.return_to_list(): return false
    var target: Control = cards[selected].tile if cards.has(selected) and cards[selected].tile.visible else _directory.search
    target.grab_focus()
    return true


func _update_rows() -> void:
    for uid: String in cards:
        var card: Dictionary = cards[uid]
        var on := uid == selected
        var color: StringName = U.SOFT
        if not card.has("plugin"):
            var summary: Array = providers[card.kind].summary(links.entry(uid))
            card.caption.text = summary[0]
            color = summary[1]
        # Under the bar HUD a selected row is a light fill, so its text stays ink.
        var lit: StringName = U.INK if BarsKit.active() else U.ACTIVE_INK
        if card.get("selected") != on:
            card.selected = on
            U.set_choice(card.tile, on)
            U.font_color(card.title, lit if on else U.INK)
            U.glyph_icon(card.arrow, "right", lit if on else U.PINE)
            card.tile.accessibility_name = card.title.text + (L10n.text(", selected") if on else "")
        card.tile.accessibility_description = card.caption.text
        U.font_color(card.caption, (U.SOFT if BarsKit.active() else U.ACTIVE_INK) if on else color)


func _show() -> void:
    _update_rows()
    U.clear(details)
    live = null
    if not cards.has(selected):
        _welcome()
        return
    var card: Dictionary = cards[selected]
    _book.panel.accessibility_name = card.title.text
    if card.has("plugin"):
        var plugin: Node = app.plugins.plugin(card.plugin)
        if not plugin or not plugin.has_method("draw_plugin_settings"):
            _welcome()
            return
        var bar := U.row(details, U.MD)
        U.texture(bar, card.art, U.ICON_FEATURE)
        U.stretch(U.trim(U.txt(bar, card.title.text, U.HEADING, U.PINE, U.HEAVY)))
        var settings := U.scroll(details)
        settings.name = "DeviceSettings"
        settings.accessibility_name = card.title.text + L10n.text(" settings")
        U.min_height(settings, U.TILE_LG)
        var box := U.col(U.stretch(U.pad(settings, U.SNUG, U.SM)), U.LG)
        plugin.draw_plugin_settings(app.modules.options.plugin_settings, box)
        return
    var record := links.entry(selected)
    var kind := links.kind_for(selected)
    var title := U.col(details, U.XS)
    U.trim(U.txt(title, record.name, U.HEADING, U.PINE, U.HEAVY))
    U.trim(U.txt(title, links.sources[kind].subtitle, U.SMALL, U.SOFT, U.REGULAR))
    _readout(details, record, kind)


func _readout(parent: Control, record: Dictionary, kind: String) -> void:
    var provider := providers[kind]
    var toolbar := Layout.flow(parent)
    provider.header(toolbar, selected)
    U.button(toolbar, links.sources[kind].edit, app.open.bind("device_edit", {"device": selected, "kind": kind}),
        U.FACE, U.INK, "edit", U.TOOL)
    var readout := U.scroll(parent)
    readout.name = "DeviceReadout"
    readout.accessibility_name = record.name
    if app.mode == "devices": U.min_height(readout, U.TILE_LG)
    var content := U.col(readout, U.MD)
    U.stretch(content, true)
    live = U.col(content, U.MD)
    provider.draw(live, record)
    _location(content, kind)


func _welcome() -> void:
    U.txt(details, L10n.text("Device details"), U.HEADING, U.PINE, U.HEAVY)
    U.wrap(U.txt(details, L10n.text("Choose a device or add a connection to get started."), U.BODY, U.SOFT))


# Forms entered through Devices keep the same directory. Other routes (e.g.
# plugin management) retain their own parent and normal Back behavior.
func _form(title: String, subtitle := "") -> VBoxContainer:
    if app.trail and app.trail.back()[0] == "device_detail":
        var window: VBoxContainer = ui.window(title, U.px(U.BOOK_WIDTH), _detail_height(), subtitle)
        details = _scrolled_body(window)
        return details
    if not app.trail or app.trail.back()[0] != "devices":
        return Book.new().setup(app, title, subtitle, Book.OWNERS.devices)
    _build_directory(app.trail.back()[1], true)
    var bar := U.row(details, U.MD)
    U.stretch(U.trim(U.txt(bar, title, U.HEADING, U.PINE, U.HEAVY)))
    if subtitle: U.trim(U.txt(details, subtitle, U.SMALL, U.SOFT))
    return details


func _location(parent: Control, kind: String) -> void:
    var props := links.attached(selected)
    var prop: String = context if context in props else (props.front() if props else "")
    var base := U.row(U.sheet(parent, U.WHITE, U.R_CONTROL, U.MD, U.GAP), U.SM)
    var glyph := U.glyph(base, "home" if prop else "link", U.ICON, U.PINE)
    glyph.size_flags_vertical = U.MID
    var where:=U.col(base,U.TIGHT)
    U.stretch(where)
    U.trim(U.txt(where, db.title(prop) if prop else L10n.text("No island link"), U.BODY, U.INK, U.HEAVY))
    var subtitle: String = db.location(prop) if prop else L10n.text("Available in Devices")
    if props.size() > 1: subtitle += "  ·  +%d more" % (props.size() - 1)
    U.trim(U.txt(where, subtitle, U.CAPTION, U.SOFT, U.REGULAR)).tooltip_text = subtitle
    if prop and app.modules.has("travel"):
        var travel_label: String = app.modules.travel.label(prop)
        if travel_label: U.round_btn(base, "location", travel_label, app.modules.travel.visit.bind(prop), U.TOOL)
    U.button(base, L10n.text("Manage links") if props else L10n.text("Link object"), app.open.bind("device_link", {"device": selected, "kind": kind}),
        U.FACE, U.INK, "link", U.TOOL)

func edit(params:Dictionary):
    var uid:String=params.get("device","")
    var previous:=links.entry(uid)
    var kind: String = params.get("kind",links.kind_for(uid))
    var source: Dictionary = links.sources.get(kind, {})
    if source.is_empty() or (not previous and (uid or not source.has("pair"))):
        app.back.call_deferred()
        return
    var prop: String = params.get("prop","")
    var frame := _form(source.edit if previous else source.pair, source.subtitle)
    connection_form(frame, kind, previous, prop)


func connection_form(frame: Control, kind: String, previous: Dictionary, prop := "", embedded := false) -> void:
    var uid: String = previous.get("id", "")
    var source := links.sources[kind]
    var fields: Control = frame
    if not embedded:
        fields = U.col(U.sheet(frame, U.WHITE, U.R_CARD, U.MD, U.MD), U.MD)
        U.txt(fields, L10n.text("Connection"), U.LEAD, U.PINE, U.HEAVY)
    var name_field := U.col(fields, U.XS)
    U.txt(name_field, L10n.text("Device name"), U.SMALL, U.INK, U.HEAVY)
    var label := U.input(name_field, source.example_name, previous.get("name", ""), U.LARGE, source.palette)
    label.accessibility_name = L10n.text("Device name")
    label.max_length = 48
    var address_field := U.col(fields, U.XS)
    U.txt(address_field, source.address_label, U.SMALL, U.INK, U.HEAVY)
    var address := U.input(address_field, source.example_address, previous.get(source.address_field, ""), U.LARGE, source.palette)
    U.interface_text(address)
    address.accessibility_name = source.address_label
    address.max_length = source.address_length
    var note: String = source.get("edit_note", source.form_note) if previous else source.form_note
    U.wrap(U.txt(address_field, note, U.SMALL, U.SOFT, U.REGULAR))
    label.text_submitted.connect(func(_value): address.grab_focus())
    if not embedded and not previous and providers[kind].has_method("suggest"):
        providers[kind].suggest(fields, label, address)
    if prop:
        U.wrap(U.txt(fields, L10n.text("This will link to %s on the island.") % db.title(prop), U.SMALL, U.PINE))
    var issue := U.wrap(U.txt(fields, "", U.SMALL, U.CORAL))
    issue.hide()
    if not embedded and previous and providers[kind].has_method("draw_device_settings"):
        providers[kind].draw_device_settings(app.modules.options.plugin_settings, frame)
    var foot := Layout.decisions(frame)
    var submit:=_save.bind(kind,uid,label,address,prop,issue,embedded)
    address.text_submitted.connect(func(_value):submit.call())
    if embedded:
        U.primary(foot, L10n.text("Save & test connection"), submit, "wifi").name = "SaveDeviceConnection"
        return
    if previous: _remove_confirmation(frame, foot, uid)
    U.cancel(foot, L10n.text("Cancel"), app.back)
    U.primary(foot, L10n.text("Save") if previous else source.submit, submit, "check")
    label.grab_focus.call_deferred()
    if previous:label.select_all()

func _save(kind:String,uid:String,label:LineEdit,address:LineEdit,prop:String,issue:Label,embedded:bool):
    var response:=links.save(kind,uid,label.text,address.text,prop)
    if response.has("error"):
        issue.text = response.error
        issue.show()
        (label if label.text.strip_edges().is_empty() else address).grab_focus()
        return
    if (response.changed or embedded) and providers[kind].has_method("address_saved"):
        providers[kind].address_saved(response.id)
    _world()
    if embedded:
        app.args.device = response.id
        if app.mode == "devices":
            app.args.detail_open = true
            app.redraw()
        else: app.open("devices", {"device":response.id})
    else:
        _return_to(response.id)

func _return_to(uid:String):
    if app.trail and app.trail.back()[0] in ["plugin_details", "device_detail"]:
        app.back()
    elif app.trail and app.trail[-1][0]=="devices":
        app.trail[-1][1]["device"]=uid
        app.trail[-1][1]["detail_open"]=not uid.is_empty()
        app.back()
    else:app.open("devices",{"device":uid},false)

func _remove_confirmation(frame: Control, actions: Control, uid: String) -> void:
    var prompt := U.sheet(frame, U.WHITE, U.R_CARD, U.MD, U.MD)
    prompt.hide()
    var body := U.col(prompt, U.MD)
    U.wrap(U.txt(body, L10n.text("Remove this saved device and its island links?"), U.BODY, U.INK))
    var choices := Layout.decisions(body)
    _keep_device = U.cancel(choices, L10n.text("Keep device"), Callable())
    _keep_device.name = "KeepDevice"
    U.danger(choices, L10n.text("Remove device"), _remove.bind(uid), "trash")
    var remove := U.danger(actions, L10n.text("Remove"), func():
        actions.hide()
        prompt.show()
        Book.Motion.reveal(prompt,db.settings.get("hud_animation"))
        _keep_device.grab_focus(), "trash")
    _keep_device.pressed.connect(func():
        prompt.hide()
        actions.show()
        remove.grab_focus())

func cancel_removal() -> bool:
    if not is_instance_valid(_keep_device) or not _keep_device.is_visible_in_tree(): return false
    _keep_device.pressed.emit()
    return true

func _remove(uid:String):
    if not links.remove(uid):
        app.toast(L10n.text("Couldn’t remove this device."),"help")
        return
    _keep_device = null
    _world()
    _return_to("")

func choose_prop(params:Dictionary):
    var uid:String=params.device
    var kind:String=params.kind
    if not providers.has(kind):
        app.back.call_deferred()
        return
    var source := links.sources[kind]
    var title: String = source.link_title
    var frame := _form(title, links.entry(uid).get("name",""))
    var menu := U.scroll(frame)
    U.min_height(menu, U.TILE_XL)
    var list:=U.col(menu)
    U.stretch(list)
    for item:Dictionary in db.objects.values():
        if item.kind!=kind:continue
        var linked:=links.linked(item.id)
        var row:=U.row(U.sheet(list,_paint(kind,U.WHITE),U.R_CARD,U.MD,U.SM),U.GAP)
        U.texture(row,U.Art.item(db,item),U.EMBLEM)
        var title_col:=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(title_col)
        U.trim(U.txt(title_col,db.title(item.id),U.LEAD,_paint(kind,U.INK),U.HEAVY))
        U.trim(U.txt(title_col,db.location(item.id),U.CAPTION,_paint(kind,U.SOFT),U.REGULAR))
        if linked:
            var device:=links.entry(linked)
            U.trim(U.txt(title_col,L10n.text("Linked to ")+device.get("name",L10n.text("another device")),U.CAPTION,_paint(kind,U.PINE)))
        if linked==uid:
            U.button(row,L10n.text("Unlink"),_attach.bind(item.id,""),_paint(kind,U.FOG),_paint(kind,U.INK),"minus")
        else:
            U.button(row,L10n.text("Replace link") if linked else L10n.text("Link"),_attach.bind(item.id,uid),_paint(kind,U.PINE),_paint(kind,U.WHITE),"link")
    var has_props:=list.get_child_count()>0
    if not has_props:
        U.texture(list,U.Art.icon(kind),U.TILE_MD)
        U.txt(list,L10n.text("No matching object yet."),U.LEAD,_paint(kind,U.SOFT),U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    var footer:=U.row(frame,U.GAP)
    U.button(footer,L10n.text("Build another") if has_props else L10n.text("Build one"),app.open.bind("build",{"kind":kind}),_paint(kind,U.MINT),_paint(kind,U.PINE),"build")
    U.gap(footer)
    U.button(footer,L10n.text("Done"),app.back,_paint(kind,U.FOG),_paint(kind,U.INK),"check")

func _attach(prop:String,uid:String):
    if not links.attach(prop,uid):
        app.toast(L10n.text("Couldn’t update the link."),"help")
        return
    _world()
    if app.mode == "device_link": app.back()
    elif app.mode == "device_detail": app.redraw()
    else: _show()

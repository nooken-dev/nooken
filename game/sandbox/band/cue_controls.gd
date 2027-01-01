extends Node
## Stores only visual playing and resting cues for the stage's video.

const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const MidiCues := preload("res://sandbox/band/midi_cues.gd")
const MAX_CUE_MS := 2_147_483_647

var _scene
var _storage_path := ""
var _midi: MidiCues
var _midi_path := ""
# A role with hand-authored cues rests until its first entrance. Each
# Vector2i holds milliseconds and a boolean as 0 or 1, ordered by time.
var _manual: Dictionary[String, Array] = {}
var _undo_role := ""
var _undo_cues: Array = []
var _page: ScrollContainer
var _playhead: Label
var _source: Label
var _import_issue: Label
var _toggles: Dictionary[String, Button] = {}
var _shown: Dictionary[String, bool] = {}
var _undo: Button
var _chooser: FileDialog


func setup(scene, storage_path: String) -> void:
    _scene = scene
    _storage_path = storage_path
    name = "BandCueControls"
    _page = _build_page()
    _load_saved()
    _update_source()
    _page.visibility_changed.connect(_visibility_changed)
    scene.desktop.add_tool("band_cues", L10n.text("Band cues"), _page,
        Vector2(U.px(U.PICKER) * 2, U.px(U.PICKER) + U.px(U.LIMIT)))
    _visibility_changed()


func activity_at(position_seconds: float) -> Dictionary:
    if not is_finite(position_seconds) or position_seconds < 0.:
        return {}
    var activity := _midi.activity_at(position_seconds) if _midi else {}
    var time := Vector2i(roundi(minf(position_seconds * 1000., MAX_CUE_MS)), 0)
    for role in _manual:
        var cues := _manual[role]
        var index := cues.bsearch_custom(time, _earlier, false) - 1
        activity[role] = index >= 0 and cues[index].y == 1
    return activity


func set_cue(role: String, position_seconds: float, active: bool) -> Error:
    if role not in MidiCues.ROLE_NAMES or not is_finite(position_seconds) \
            or position_seconds < 0. or position_seconds * 1000. > MAX_CUE_MS:
        return ERR_INVALID_PARAMETER
    var cue := Vector2i(roundi(position_seconds * 1000.), int(active))
    var previous: Array = _manual.get(role, [])
    var next := previous.duplicate()
    var index := next.bsearch_custom(cue, _earlier)
    if index < next.size() and next[index].x == cue.x:
        if next[index] == cue:
            return OK
        next[index] = cue
    else:
        next.insert(index, cue)
    var result := _replace_cues(role, next)
    if result == OK:
        _undo_role = role
        _undo_cues = previous
    return result


func undo_cue() -> Error:
    if _undo_role.is_empty():
        return ERR_DOES_NOT_EXIST
    var result := _replace_cues(_undo_role, _undo_cues)
    if result == OK:
        _undo_role = ""
        _undo_cues = []
    return result


func load_midi(path: String) -> Error:
    var candidate := MidiCues.new()
    var result := _read_midi(candidate, path)
    if result != OK:
        return result
    result = _save(path, _manual)
    if result == OK:
        _midi = candidate
        _midi_path = path
        _update_source()
    return result


func _build_page() -> ScrollContainer:
    var page := Enamel.scroll(null)
    page.name = "BandCues"
    var contents := U.col(U.stretch(U.pad(page, U.MD, U.SM), true), U.MD)
    var face := U.sheet(contents, &"sandbox.field", 0, U.LG, U.SM)
    Enamel.panel(face, Enamel.Face.WELL, U.LG, U.SM)
    _playhead = Enamel.label(U.wrap(U.txt(face, "", U.LEAD, &"sandbox.readout", U.HEAVY)))
    _playhead.name = "Playback"

    var parts := U.col(contents, U.XS)
    Enamel.label(U.wrap(U.txt(parts, L10n.text("Toggle a part at its entrance or rest."),
        U.BODY, &"sandbox.readout")))
    var labels := [L10n.text("Singer"), L10n.text("Guitar"), L10n.text("Bass"), L10n.text("Drums")]
    for index in MidiCues.ROLE_NAMES.size():
        var role: String = MidiCues.ROLE_NAMES[index]
        var row := U.row(parts, U.MD)
        Enamel.label(U.wrap(U.txt(row, labels[index], U.LEAD, &"sandbox.readout")))
        var button := U.toggle(row, labels[index], false, _toggle.bind(role))
        button.name = role.capitalize() + "Cue"
        button.disabled = true
        Enamel.toggle(button, false)
        _toggles[role] = button
        _shown[role] = false
    _undo = Enamel.button(U.secondary(parts, L10n.text("Undo cue"), undo_cue, "undo"))
    _undo.name = "UndoCue"
    _undo.disabled = true

    var source := U.col(contents, U.XS)
    _source = Enamel.label(U.trim(U.txt(source, "", U.BODY, &"sandbox.readout")))
    var choose := Enamel.button(U.secondary(source, L10n.text("Import MIDI"), _open_chooser, "folder"))
    choose.name = "ImportMidi"
    _import_issue = Enamel.label(U.wrap(U.txt(source, "", U.BODY, &"sandbox.readout")))
    _import_issue.hide()
    return page


func _visibility_changed() -> void:
    set_process(_page.is_visible_in_tree())
    if is_processing():
        _refresh()


func _process(_delta: float) -> void:
    _refresh()


func _refresh() -> void:
    var position := _position()
    var ready := position >= 0.
    _playhead.text = L10n.text("Playback %s") % _clock(position) if ready \
        else L10n.text("Open the band video in Firefox to set cues.")
    var activity := activity_at(position)
    for role in _toggles:
        var button := _toggles[role]
        button.disabled = not ready
        var active: bool = activity.get(role, false)
        if _shown[role] != active:
            _shown[role] = active
            Enamel.toggle(button, active)
    _undo.disabled = _undo_role.is_empty()


func _position() -> float:
    var position: float = _scene.band_stage.cue_position()
    return position if is_finite(position) and position * 1000. <= MAX_CUE_MS else -1.


func _toggle(role: String) -> void:
    var position := _position()
    if position < 0.:
        return
    set_cue(role, position, not activity_at(position).get(role, false))
    _refresh()


func _open_chooser() -> void:
    if not _chooser:
        _chooser = FileDialog.new()
        _chooser.name = "ChooseMidi"
        _chooser.title = L10n.text("Choose a MIDI file")
        _chooser.access = FileDialog.ACCESS_FILESYSTEM
        _chooser.file_mode = FileDialog.FILE_MODE_OPEN_FILE
        _chooser.filters = PackedStringArray(["*.mid, *.midi; " + L10n.text("MIDI files")])
        _chooser.transient = true
        _chooser.exclusive = true
        _chooser.file_selected.connect(load_midi)
        add_child(_chooser)
        var documents := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
        if DirAccess.dir_exists_absolute(documents):
            _chooser.current_dir = documents
    var folder := _midi_path.get_base_dir()
    if folder and DirAccess.dir_exists_absolute(folder):
        _chooser.current_dir = folder
    _chooser.popup_centered_clamped(Vector2i(U.px(U.LIMIT) * 2, U.px(U.PICKER) * 2))


func _update_source() -> void:
    _source.text = _midi_path.get_file() if _midi_path else L10n.text("No MIDI file selected.")


func _read_midi(candidate: MidiCues, path: String) -> Error:
    var result := ERR_INVALID_PARAMETER
    if path.is_absolute_path() and not path.contains("://") and path.get_extension().to_lower() in ["mid", "midi"]:
        result = candidate.load_file(path)
    _import_issue.visible = result != OK
    if result != OK:
        _import_issue.text = L10n.text("That MIDI file has no band parts.") if result == ERR_DOES_NOT_EXIST \
            else L10n.text("Could not read that MIDI file.")
    return result


func _replace_cues(role: String, cues: Array) -> Error:
    var next := _manual.duplicate()
    if cues.is_empty():
        next.erase(role)
    else:
        next[role] = cues
    var result := _save(_midi_path, next)
    if result == OK:
        _manual = next
    return result


func _load_saved() -> void:
    if not FileAccess.file_exists(_storage_path):
        return
    var config := ConfigFile.new()
    if config.load(_storage_path) != OK:
        _scene.desktop.notice.emit(L10n.text("Could not read saved band cues."))
        return
    for role: String in MidiCues.ROLE_NAMES:
        var saved: Variant = config.get_value("cues", role, [])
        if not saved is Array:
            continue
        var cues: Array[Vector2i] = []
        var last := -1
        for cue: Variant in saved:
            if cue is Vector2i and cue.x > last and cue.y in [0, 1]:
                cues.append(cue)
                last = cue.x
        if not cues.is_empty():
            _manual[role] = cues
    var path: Variant = config.get_value("midi", "path", "")
    if path is String and not path.is_empty():
        _midi_path = path
        var candidate := MidiCues.new()
        if _read_midi(candidate, path) == OK:
            _midi = candidate


func _save(midi_path: String, manual: Dictionary[String, Array]) -> Error:
    var config := ConfigFile.new()
    config.set_value("midi", "path", midi_path)
    for role in manual:
        config.set_value("cues", role, manual[role])
    var result := DirAccess.make_dir_recursive_absolute(_storage_path.get_base_dir())
    if result == OK:
        var temporary := "%s.%d.tmp" % [_storage_path, OS.get_process_id()]
        result = config.save(temporary)
        if result == OK:
            result = DirAccess.rename_absolute(temporary, _storage_path)
        if result != OK and FileAccess.file_exists(temporary):
            DirAccess.remove_absolute(temporary)
    if result != OK:
        _scene.desktop.notice.emit(L10n.text("Could not save band cues."))
    return result


static func _clock(position: float) -> String:
    var milliseconds := roundi(position * 1000.)
    var seconds := floori(milliseconds / 1000.)
    return "%02d:%02d.%03d" % [floori(seconds / 60.), seconds % 60, milliseconds % 1000]


static func _earlier(first: Vector2i, second: Vector2i) -> bool:
    return first.x < second.x

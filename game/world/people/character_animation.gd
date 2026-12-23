extends RefCounted
## Plays only the imported transform tracks and keeps them on the host's clock.

const Clips := preload("res://world/people/character_clips.gd")
const SOCKETS := {&"Head": &"HeadSocket", &"ForearmL": &"LeftWristSocket",
    &"ForearmR": &"RightWristSocket", &"Body": &"BodySocket",
    &"Carry": &"CarrySocket", &"Phone": &"PhoneSocket"}

var player: AnimationPlayer
var _current := &""
var _sockets: Dictionary[StringName, Node3D] = {}


static func prepare(scene: Node3D) -> String:
    var mixers := scene.find_children("*", "AnimationPlayer", true, false)
    if mixers.is_empty(): return Clips.missing_message([])
    if mixers.size() != 1: return L10n.text("The GLB needs one character animation player.")
    var mixer := mixers[0] as AnimationPlayer
    if not mixer.has_animation_library(&""): return Clips.missing_message([])
    var library := mixer.get_animation_library(&"")
    var names := library.get_animation_list()
    var missing := Clips.missing_message(names)
    if missing: return missing
    var root := mixer.get_node_or_null(mixer.root_node)
    if not root: return L10n.text("Couldn’t open the character clips.")
    var reset := Animation.new()
    var tracks := {}
    for name: StringName in names:
        if name not in Clips.ALLOWED: return L10n.text("Couldn’t import the %s clip.") % name
        var clip := library.get_animation(name)
        if clip.get_track_count() == 0: return L10n.text("%s needs a transform track.") % name
        if not is_finite(clip.length) or clip.length <= 0.: return L10n.text("%s needs a nonzero duration.") % name
        clip.loop_mode = Animation.LOOP_NONE if name in Clips.SHOTS else Animation.LOOP_LINEAR
        for index in clip.get_track_count():
            var path := clip.track_get_path(index)
            var type := clip.track_get_type(index)
            var key := [path, type]
            if tracks.has(key): continue
            var rest: Variant = _rest(root, path, type)
            if rest == null: return L10n.text("The %s clip has an invalid transform track.") % name
            var track := reset.add_track(type)
            reset.track_set_path(track, path)
            reset.track_insert_key(track, 0., rest)
            tracks[key] = true
    library.add_animation(&"RESET", reset)
    mixer.deterministic = true
    mixer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
    return ""


static func _rest(root: Node, path: NodePath, type: Animation.TrackType) -> Variant:
    if type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D] or path.is_absolute():
        return null
    var target := root.get_node_or_null(NodePath(path.get_concatenated_names())) if path.get_name_count() else root
    if not target is Node3D or (target != root and not root.is_ancestor_of(target)): return null
    var skeleton: Skeleton3D
    var bone := -1
    if path.get_subname_count():
        if not target is Skeleton3D or path.get_subname_count() != 1: return null
        skeleton = target
        bone = skeleton.find_bone(path.get_subname(0))
        if bone < 0: return null
    match type:
        Animation.TYPE_POSITION_3D: return skeleton.get_bone_pose_position(bone) if skeleton else target.position
        Animation.TYPE_ROTATION_3D: return skeleton.get_bone_pose_rotation(bone) if skeleton else target.quaternion
        Animation.TYPE_SCALE_3D: return skeleton.get_bone_pose_scale(bone) if skeleton else target.scale
    return null


func setup(model: Node3D, mixer: AnimationPlayer) -> void:
    player = mixer
    for socket: StringName in SOCKETS:
        var node := model.find_child(String(SOCKETS[socket]), true, false) as Node3D
        if node: _sockets[socket] = node
    _loop(&"idle", 0.)


func socket(id: StringName) -> Node3D:
    return _sockets.get(id)


func follow(actor, action: String, dt: float) -> void:
    if actor._seated and actor._sit < .999:
        sample(&"sit_down", actor._sit)
        return
    if not actor._seated and actor._sit > .001:
        sample(&"stand_up", 1. - actor._sit)
        return
    if action in ["phone", "work", "inspect_wrist"] or action in actor.PHOTO_POSES:
        var clip := StringName(action)
        if actor._seated and action != "work":
            var seated := StringName(action + "_sit")
            clip = seated if player.has_animation(seated) else &"sit"
        _loop(clip, dt)
        return
    if actor._gesture:
        var clip := StringName(actor._gesture)
        if clip in Clips.SHOTS:
            sample(clip, actor._beat / float(actor._LENGTH[actor._gesture]))
        else:
            _loop(clip, dt)
        return
    var gesture: StringName = actor._daily.clip()
    if gesture:
        sample(gesture, actor._daily.progress())
        return
    if actor._seated:
        _loop(&"sit", dt)
    elif actor._gait.move > .15:
        var running: bool = actor._gait.run > .45
        var clip := &"run" if running else &"walk"
        if action == "carry": clip = &"carry_run" if running else &"carry_walk"
        sample(clip, actor._gait._cycle)
    else:
        _loop(&"carry" if action == "carry" else &"idle", dt)


func _loop(clip: StringName, dt: float) -> void:
    if clip != _current:
        _current = clip
        player.play(clip, .12)
    player.advance(dt)


func sample(clip: StringName, progress: float) -> void:
    if clip != _current:
        _current = clip
        player.play(clip, 0.)
    player.seek(player.get_animation(clip).length * clampf(progress, 0., 1.), true)

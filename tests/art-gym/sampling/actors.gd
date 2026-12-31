extends SceneTree

const Motion = preload("motion.gd")
const C = Motion.Actor.Courier
const Watch = preload("res://plugins/bundled/watch/wristwatch.gd")

func _initialize():
    _capture.call_deferred()

func _channels(a, name):
    var c = a._courier
    var lids := Vector3.ZERO
    var brows := Vector2.ZERO
    var angles := Vector2.ZERO
    var grip := Vector2.ZERO
    var gaze := Vector2(clampf((a._eyes.x - .69 * a._glance.x) * .018 - .004 * a._thinking, -.008, .008),
        clampf((.7 * a._glance.y - a._eyes.y) * .016 + .003 * a._thinking - .004 * a._phone - .005 * a._checking, -.006, .006))
    var mouth := Vector4.ZERO
    var worry := .0
    var speech := .0
    var jaw := .0
    if c:
        lids = c._lids
        gaze = Vector2(c.face.get_blend_shape_value(C.RIGHT) - c.face.get_blend_shape_value(C.LEFT),
            c.face.get_blend_shape_value(C.UP) - c.face.get_blend_shape_value(C.DOWN))
        brows = Vector2(c.face.get_blend_shape_value(C.LIFT_L), c.face.get_blend_shape_value(C.LIFT_R))
        mouth = Vector4(c.face.get_blend_shape_value(C.JAW), c.face.get_blend_shape_value(C.LAUGH),
            c.face.get_blend_shape_value(C.OOH), c.face.get_blend_shape_value(C.FOCUS))
        worry = c.face.get_blend_shape_value(C.WORRY)
        grip = c.grip
    else:
        lids = Vector3(a._resident_lids.x, a._resident_lids.y, a._joy - a._sleepy)
        for i in 2:
            var side = a._rig_sides[i]
            brows[i] = (side.brow.position.y - side.brow_rest.y) / .023
            angles[i] = side.brow.rotation.z
        if a._field and a._field.gear:
            var eye = a._rig_sides[0]
            var delta: Vector3 = eye.eye.position - eye.eye_rest
            gaze = Vector2(delta.x, delta.y)
        gaze /= Vector2(.008, .006)
        var j:Vector3 = a._resident_jaw
        mouth = Vector4(j.x, j.y, j.z, .0)
        if name == "hermes":
            speech = a._speech
            jaw = a._jaw
            mouth = a._hermes_head.get_instance_shader_parameter(&"pose")
            mouth.w = .0
            if a._field.gear == "lens":
                lids.x = 1. - a._rig_sides[0].eye.scale.y
    return PackedFloat32Array([lids.x,lids.y,lids.z,gaze.x,gaze.y,brows.x,brows.y,
        mouth.x,mouth.y,mouth.z,mouth.w,worry,grip.x,grip.y,angles.x,angles.y,
        a._wave,a._joy,a._thinking,a._sleepy,a._phone,a._remote,a._age,speech,jaw])

# A chair and keyboard in the shore layout. Only the transforms are
# recorded here. The viewer mounts the same furniture from its catalogue.
func _station(parent, actor) -> Array:
    var chair := Node3D.new()
    var keys := Node3D.new()
    parent.add_child(chair)
    parent.add_child(keys)
    var offset: Vector3 = actor.seat_offset(preload("res://world/seating.gd").SURFACES.chair[0])
    chair.position = -offset
    keys.rotation.y = PI
    keys.position = Vector3(0., .86 - offset.y, .6102)
    var paired: bool = actor.fit_desk(chair, keys, offset)
    assert(paired)
    return [chair, keys]


func _capture():
    var output := OS.get_cmdline_user_args()[0]
    var data := FileAccess.open(output + ".f32",FileAccess.WRITE)
    var catalog := []
    var parent := Node3D.new()
    root.add_child(parent)
    for entry in Motion.cast_list():
        var motion := Motion.new()
        var actor = motion.mount(parent, entry.id)
        var nodes := {"Model": actor._model}
        for key in C.JOINTS + [&"Locks",&"Tail",&"EarL",&"EarR",&"Crest",&"Sailor",&"Beanie",&"Phone",&"Pencil",&"Notebook"]:
            if actor._part.has(key): nodes[String(key)] = actor._part[key]
        if entry.id == "hermes":
            nodes.HermesHead = actor._hermes_head
            nodes.HermesBody = actor._part.Body.get_node("Torso")
        if actor._field:
            nodes.Socket = actor.hand_socket
            for key in ["lens","folder","sheet","terminal","lid","cursor","check","approve","decline"]:
                nodes[key] = actor._field.kit.get(key)
        var wristwatch: Node3D
        var watch_pose: Node3D
        var joints := PackedInt32Array()
        if actor._courier:
            wristwatch = Watch.new()
            assert(actor.attach_accessory(&"nooken.watch", &"ForearmL", wristwatch))
            watch_pose = Node3D.new()
            actor._model.add_child(watch_pose)
            nodes.NookenWatch = watch_pose
            var rig: Skeleton3D = actor._courier.skeleton
            for i in rig.get_bone_count():
                var name := String(rig.get_bone_name(i))
                if name.begins_with(C.SourceRig.PREFIX):
                    joints.append(i)
                    nodes[name] = null
        entry.nodes = nodes.keys()
        entry.clips = Motion.clips(entry.id)
        for clip in entry.clips:
            var station := _station(parent, actor) if clip.id == "work" else []
            var buffer := PackedFloat32Array()
            var mark_steps: bool = actor._courier != null and clip.id in ["walk", "run"]
            if mark_steps: clip.markers = {}
            for frame in clip.frames:
                motion.sample(clip.id,frame)
                if wristwatch:
                    watch_pose.global_transform = wristwatch.global_transform
                    watch_pose.visible = clip.id == "inspect_wrist"
                if mark_steps and actor.footfall:
                    clip.markers[frame] = "L heel" if actor._gait.feet[0].planted else "R heel"
                buffer.append_array(_channels(actor, entry.id))
                for foot in actor._gait.feet:
                    buffer.append_array(PackedFloat32Array([foot.target.x,foot.target.y,foot.target.z]))
                for node:Node3D in nodes.values():
                    if not node: continue
                    var p := node.position
                    var q := node.quaternion
                    var s := node.scale
                    buffer.append_array(PackedFloat32Array([p.x,p.y,p.z,q.x,q.y,q.z,q.w,s.x,s.y,s.z,float(node.visible)]))
                for i in joints:
                    var t: Transform3D = actor._courier.skeleton.get_bone_pose(i)
                    var p := t.origin
                    var q := t.basis.get_rotation_quaternion()
                    buffer.append_array(PackedFloat32Array([p.x,p.y,p.z,q.x,q.y,q.z,q.w,1.,1.,1.,1.]))
                if actor._courier:
                    var curls: Vector3 = actor._courier.curls
                    var face = actor._courier.face
                    buffer.append_array(PackedFloat32Array([curls.x, curls.y, curls.z,
                        face.get_blend_shape_value(C.GASP), face.get_blend_shape_value(C.KNIT_L),
                        face.get_blend_shape_value(C.KNIT_R)]))
            if station:
                entry.station = station.map(func(part): return [part.position.x, part.position.y, part.position.z])
                actor.leave_desk()
                for part in station: part.free()
                actor.transform = Transform3D.IDENTITY
            data.store_buffer(buffer.to_byte_array())
        catalog.append(entry)
        actor.free()
        print("Sampled ",entry.id)
    data.close()
    var file := FileAccess.open(output + ".json",FileAccess.WRITE)
    file.store_string(JSON.stringify(catalog))
    file.close()
    quit()

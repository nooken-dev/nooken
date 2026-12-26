extends RefCounted
## These libraries store each hinge or dye layer at a workshop origin.
## Use the same sockets, themed colours and silhouettes as the character rigs.
const Wardrobe := preload("res://world/people/agent_wardrobe.gd")
const FieldKit := preload("res://world/people/field_kit.gd")
const Art := preload("res://world/people/attention_art.gd")
const Fairy := preload("res://world/people/fairy_sprite.gd")
const Umbrella := preload("res://world/people/attention_umbrella.gd")
const Balloons := preload("res://world/people/attention_balloons.gd")
const Watch := preload("res://plugins/bundled/watch/wristwatch.gd")
const Visor := preload("res://plugins/bundled/visor/visor.gd")
const Actor := preload("res://world/people/actor.gd")


static func make(parent: Node3D, kind: String, style: int) -> Node3D:
    match kind:
        "messenger", "kitt_portal":
            var actor: Actor = Actor.new() if kind == "kitt_portal" else load(
                "res://plugins/external/hermes/character/hermes.gd").new()
            # The messenger binds the skin against the rig's global basis.
            parent.add_child(actor)
            actor.setup("player", style)
            actor._age = 0.
            actor._blink = 3.
            actor.pose(0., "", .08)
            return actor
        "visor":
            var visor := Visor.new()
            visor.show()
            return visor
        "wristwatch":
            var watch := Watch.new()
            watch.strap(style)
            watch.levels(Vector3(.32, .61, .78))
            watch.show()
            return watch
        "pendant":
            var chain: Node3D = load("res://plugins/external/tailscale/pendant.gd").new()
            chain.connected(style == 0)
            return chain
        "scarf", "spectacles", "headset", "beret":
            return Wardrobe.make("otter", Wardrobe._NAMES.find(StringName(kind.capitalize())), style)
        "lens", "folder", "terminal", "control", "review":
            var kit := FieldKit.new()
            kit.lens.visible = kind == "lens"
            kit.folder.visible = kind == "folder"
            kit.terminal.visible = kind == "terminal"
            kit.check.visible = kind in ["control", "review"]
            kit.present_review(kind == "review")
            return kit
        "fairy": return Fairy.new()
        "bottle":
            var bottle := Node3D.new()
            var cork := Node3D.new()
            cork.name = "Stopper"
            bottle.add_child(cork)
            Fairy.bottle(bottle, cork)
            return bottle
        "umbrella":
            var storm := Umbrella.new()
            var umbrella := storm._umbrella
            storm.remove_child(umbrella)
            storm.free()
            return umbrella
        "balloons", "lantern", "harness":
            var equipment := Balloons.new()
            equipment._cluster.visible = kind == "balloons"
            equipment._harness.visible = kind == "harness"
            equipment._torch.visible = kind == "lantern"
            equipment._set_light(0.)
            equipment.show()
            return equipment
        "glass_tap", "cinder", "sweat_drop":
            var effect := Node3D.new()
            if kind == "glass_tap":
                var glass := Art.paint(&"attention_knock.glass")
                glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
                glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
                Art.mount(effect, &"GlassTap", glass)
            elif kind == "cinder":
                Art.mount(effect, &"Cinder", Art.paint(&"attention_umbrella.ember", .94))
            else:
                Art.mount(effect, &"SweatDrop", Art.paint(&"attention_umbrella.droplet", .32))
            return effect
    return null


static func pose(node: Node3D, kind: String, seconds: float, amount: float) -> void:
    match kind:
        "terminal":
            node.lid.rotation.x = .51 + .55 * amount
            node.cursor.position = Vector3(.098 + .013 * posmod(floori(seconds * 4.), 5), .059, -.033)
        "folder":
            node.sheet.position = Vector3(.005 + .019 * amount, .028 + .077 * amount, .017)
            node.sheet.rotation.z = -.041 - .058 * amount
        "control", "review":
            var press := smoothstep(.66, .98, amount)
            node.approve.position.z = FieldKit.CAP_Z - .053 * press
            node.review.position.z = node.approve.position.z
            node.decline.position.z = FieldKit.CAP_Z - .053 * smoothstep(.66, .98, 1. - amount)
        "bottle":
            var cork := node.get_node("Stopper") as Node3D
            cork.position = Vector3(.11 * amount, .266 + .13 * sqrt(amount), .0)
            cork.rotation.z = -.73 * amount
        "fairy":
            node.flutter(fposmod(seconds, 5.), .4 + .35 * sin(14. * seconds), amount)
        "balloons":
            _sway(node, seconds)
        "lantern":
            var beat := fposmod(seconds, Balloons.SIGNAL_PERIOD)
            node._set_light(Balloons._pulse(beat, Balloons._symbol(beat)))
            # The bloom card normally faces the gameplay camera.
            node._beam.hide()


static func _sway(rig: Balloons, t: float) -> void:
    # Match the fully inflated section of hold() without an actor or camera.
    for i in rig._envelopes.size():
        var balloon := rig._envelopes[i]
        var sway := sin(t * 2.27 + i * 1.95)
        balloon.position = Balloons.ENVELOPES[i] + Vector3.UP * (.031 * sway)
        balloon.rotation.z = .12 * (1 - i) + .032 * sway
        var knot := balloon.transform * (Vector3.DOWN * .413)
        var clip := Vector3.UP * .025
        var axis := knot - clip
        var turn := Basis(Quaternion(Vector3.UP, axis.normalized()))
        rig._tethers[i].transform = Transform3D(
            turn.scaled_local(Vector3(1., axis.length(), 1.)), (knot + clip) * .5)

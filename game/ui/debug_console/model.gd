extends RefCounted

const Kit = preload("res://features/objects/kit.gd")
const MODEL := preload("res://ui/debug_console/console.glb")


static func make(style: int) -> Node3D:
    var console := MODEL.instantiate() as Node3D
    Kit.set_style(console, style)
    return console

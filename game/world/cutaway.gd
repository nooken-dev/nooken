extends RefCounted
## A camera blocker keeps its original paint. Limit its contribution to the
## nearest surface, so needles and windows behind a rooftop don't accumulate.
const Props=preload("res://world/props.gd")
const DEPTH={
    Props.Pieces.FORM:preload("res://world/scenery/form_depth.gdshader"),
    Props.Pieces.STATIC_FORM:preload("res://world/scenery/form_depth.gdshader"),
    Props.Garden.SKIN:preload("res://features/garden/garden_depth.gdshader"),
    Props.Kit.GLAZE:preload("res://features/objects/glaze_depth.gdshader"),
}
static var _depth_paints:Dictionary={}
static var _gl_shaders:Dictionary={}
static var _gl:=RenderingServer.get_current_rendering_method()=="gl_compatibility"


# Only attach the extra pass during a fade. Godot sorts it just ahead of the
# transparent paint and behind the opaque scene, which already includes Kitt.
static func _limit_layers(mesh:MeshInstance3D):
    var paint:=mesh.material_override as ShaderMaterial
    if not paint or mesh.material_overlay:return
    var christmas := Props.christmas()
    var holiday: bool = christmas != null and paint.shader == christmas.SKIN
    var shader: Shader = christmas.DEPTH if holiday else DEPTH.get(paint.shader)
    if shader:
        if not _depth_paints.has(paint.shader):
            var depth:=ShaderMaterial.new()
            depth.shader=shader
            depth.render_priority=-1
            if holiday:christmas.set_depth_pass(depth)
            _depth_paints[paint.shader]=depth
        mesh.material_overlay=_depth_paints[paint.shader]


# OpenGL ignores GeometryInstance3D.transparency. Give only the blocking
# instance an alpha variant of its opaque paint, keeping all palette and
# vertex animation parameters. Each shader is compiled once per session.
static func _gl_begin(mesh:MeshInstance3D):
    var paint:=mesh.get_active_material(0) as ShaderMaterial
    if not paint or not paint.shader:return
    if not _gl_shaders.has(paint.shader):
        var code:=paint.shader.code
        var entry:=code.find("void fragment()")
        if entry<0 or code.contains("ALPHA"):return
        var brace:=code.find("{",entry)
        if brace<0:return
        var shader:=Shader.new()
        shader.code=code.insert(brace+1,"\n    ALPHA = cutaway_opacity;").insert(entry,"uniform float cutaway_opacity;\n")
        _gl_shaders[paint.shader]=shader
    var ghost:=paint.duplicate() as ShaderMaterial
    ghost.shader=_gl_shaders[paint.shader]
    mesh.set_meta(&"_cutaway_paint",[mesh.material_override,ghost])
    mesh.material_override=ghost


static func apply(root:Node3D,value:float,previous:float,overlap:=false):
    if root is MeshInstance3D:
        # A flying camera can see several fading crowns at different depths.
        # One crown's depth mask would punch a hole through the next one.
        if value>0. and not overlap and not root.material_overlay:
            _limit_layers(root)
        elif (value==0. or overlap) and root.material_overlay and root.material_overlay in _depth_paints.values():
            root.material_overlay=null
        if _gl and previous==0. and value>0. and root.mesh and root.mesh.get_surface_count()>0:
            _gl_begin(root)
        if _gl and root.has_meta(&"_cutaway_paint"):
            var pair:Array=root.get_meta(&"_cutaway_paint")
            if root.material_override==pair[1]:
                if value==0.:root.material_override=pair[0]
                else:pair[1].set_shader_parameter("cutaway_opacity",1.-value)
            if value==0.:root.remove_meta(&"_cutaway_paint")
    if root is GeometryInstance3D:root.transparency=value
    for child in root.get_children():
        if child is Node3D:apply(child,value,previous,overlap)

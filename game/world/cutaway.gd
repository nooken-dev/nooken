extends RefCounted
## A camera blocker keeps its original paint. Limit its contribution to the
## nearest surface, so needles and windows behind a rooftop don't accumulate.
const Props=preload("res://world/props.gd")
const Paint=preload("res://assets/shaders/paint_material.gd")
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
    var shader: Shader = christmas.DEPTH if holiday else DEPTH.get(Paint.original(paint.shader))
    if shader:mesh.material_overlay=_depth_paint(shader,holiday)


static func _depth_paint(shader:Shader,holiday:=false)->ShaderMaterial:
    if not _depth_paints.has(shader):
        var depth:=ShaderMaterial.new()
        depth.shader=shader
        depth.render_priority=-1
        if holiday:Props.christmas().set_depth_pass(depth)
        _depth_paints[shader]=depth
    return _depth_paints[shader]


# OpenGL ignores GeometryInstance3D.transparency. Give only the blocking
# instance an alpha variant of its opaque paint, keeping all palette and
# vertex animation parameters. Each shader is compiled once per session.
static func _gl_begin(mesh:MeshInstance3D):
    var paint:=mesh.get_active_material(0) as ShaderMaterial
    if not paint or not paint.shader:return
    var source:=Paint.original(paint.shader)
    if not _gl_shaders.has(source):
        var code:=source.code
        var entry:=code.find("void fragment()")
        if entry<0 or code.contains("ALPHA"):return
        var brace:=code.find("{",entry)
        if brace<0:return
        var shader:=Shader.new()
        shader.code=code.insert(brace+1,"\n    ALPHA = cutaway_opacity;").insert(entry,"uniform float cutaway_opacity;\n")
        _gl_shaders[source]=shader
    var ghost:=paint.duplicate() as ShaderMaterial
    if ghost is Paint:ghost.bind_source(_gl_shaders[source])
    else:ghost.shader=_gl_shaders[source]
    mesh.set_meta(&"_cutaway_paint",[mesh.material_override,ghost])
    mesh.material_override=ghost


# GLBs carry materials on individual surfaces. A single depth overlay would
# also seal the windows of a mesh that contains both glass and solid panels.
# Share the temporary paints within this object only. Other placements can
# have a different opacity or still be fully visible.
static func _model_layers(mesh:MeshInstance3D,value:float,previous:float,paints:Dictionary):
    if previous==0. and value>0. and not mesh.material_override and not mesh.material_overlay:
        var surfaces:Dictionary={}
        for i in mesh.mesh.get_surface_count():
            if mesh.get_surface_override_material(i):continue
            var source:=mesh.mesh.surface_get_material(i) as BaseMaterial3D
            if not source or source.next_pass:continue
            var solid:=source.transparency==BaseMaterial3D.TRANSPARENCY_DISABLED
            if not solid and not _gl:continue
            if not paints.has(source):
                var ghost:=source.duplicate() as BaseMaterial3D
                if solid:ghost.next_pass=_depth_paint(DEPTH[Props.Kit.GLAZE])
                if _gl:ghost.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
                paints[source]=ghost
            surfaces[i]=paints[source]
            mesh.set_surface_override_material(i,paints[source])
        if surfaces:mesh.set_meta(&"_cutaway_surfaces",surfaces)
    if not mesh.has_meta(&"_cutaway_surfaces") or (not _gl and value>0.):return
    var active:Dictionary=mesh.get_meta(&"_cutaway_surfaces")
    for i:int in active:
        if mesh.get_surface_override_material(i)!=active[i]:continue
        if value==0.:
            mesh.set_surface_override_material(i,null)
        else:
            var source:=mesh.mesh.surface_get_material(i) as BaseMaterial3D
            active[i].albedo_color.a=source.albedo_color.a*(1.-value)
    if value==0.:mesh.remove_meta(&"_cutaway_surfaces")


static func apply(root:Node3D,value:float,previous:float,overlap:=false,paints:Dictionary={}):
    if root is MeshInstance3D:
        # A flying camera can see several fading crowns at different depths.
        # One crown's depth mask would punch a hole through the next one.
        if value>0. and not overlap and not root.material_overlay:
            _limit_layers(root)
        elif (value==0. or overlap) and root.material_overlay and root.material_overlay in _depth_paints.values():
            root.material_overlay=null
        if not overlap and root.mesh is ArrayMesh:
            _model_layers(root,value,previous,paints)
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
        if child is Node3D:apply(child,value,previous,overlap,paints)

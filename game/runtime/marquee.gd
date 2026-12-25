extends RefCounted
## Screen rectangle tests the projected center of each visible object. Picking
## a support includes its contents without detaching them from the surface.
const U=preload("res://ui/paint.gd")
const SHADER=preload("res://assets/shaders/selected.gdshader")
var active:=false
var frame:Panel
var initial:=Vector2.ZERO
var original:Array=[]
var additive:=false
var click_target:=""
var dragged:=false
var marks:={}
var app
var stage
var db
var b

func setup(controller):
    app=controller
    b=app.builder
    stage=app.stage
    db=app.db
    b.refresh.connect(refresh)

func normalized(ids:Array)->Array:
    var picked := {}
    for id in ids: picked[id] = true
    var list:Array=[]
    for id in picked:
        if not db.objects.has(id):continue
        var o:Dictionary=db.objects[id]
        if not picked.has(o.on):list.append(id)
    return list

func begin(at:Vector2,add:bool,target:=""):
    if active:finish(false)
    initial=at
    original=b.selected.duplicate()
    additive=add
    click_target=target
    dragged=false
    active=true
    frame=U.panel(app.ui.floating,&"marquee.fill",U.R_CHIP)
    frame.add_theme_stylebox_override("panel",U.plate(&"marquee.selection",U.R_CHIP,0,0,0,&"marquee.border",U.FOCUS))
    frame.visible=false

func drag(at:Vector2):
    if not active:return
    var rect:=Rect2(initial,at-initial).abs()
    var show_box:=initial.distance_to(at)>=7.
    dragged=dragged or show_box
    frame.visible=show_box
    frame.position=rect.position
    frame.size=rect.size
    var selection:Array=original.duplicate() if additive else []
    if show_box:
        for id in stage.boxes:
            if id in selection or not stage.nodes[id].visible or float(stage.hidden.get(id,0.))>.48:continue
            var data:Dictionary=stage.boxes[id]
            if data.kind=="roof" and stage.hide_roofs:continue
            var centre:Vector3=stage.table.to_global(data.draw.center) if data.has("draw") else data.center
            if stage.camera.is_position_behind(centre):continue
            if rect.has_point(stage.camera.unproject_position(centre)):
                for member in db.group_ids(id):
                    if not member in selection:selection.append(member)
    var next=normalized(selection)
    if next!=b.selected:
        b.selected=next
        refresh()
        b.feedback.emit(L10n.text("%d selected   ·   Release to finish")%next.size(),true)

func finish(accept:=true):
    if not active:return
    active=false
    if is_instance_valid(frame):frame.free()
    frame=null
    if not accept:
        b.selected=original.duplicate()
    elif click_target and not dragged:
        var selection:=original.duplicate()
        var remove:=click_target in selection
        for member in db.group_ids(click_target):
            if remove:
                selection.erase(member)
            elif member not in selection:
                selection.append(member)
        b.selected=normalized(selection)
    original.clear()
    b.refresh.emit()

func clear():
    if active:
        active=false
        if is_instance_valid(frame):frame.free()
        original.clear()
    for node in marks.values():node.free()
    marks.clear()

func refresh():
    if not stage.editing or b.mode!="select":
        clear()
        return
    for id in marks.keys():
        if id not in b.selected or not stage.nodes.has(id):
            marks[id].free()
            marks.erase(id)
    for id in b.selected:
        if not stage.nodes.has(id):continue
        if not marks.has(id):
            var stamp:=MeshInstance3D.new()
            var shape:=PlaneMesh.new()
            var dim:Array=db.spec(id).size
            shape.size=Vector2(dim[0],dim[1])+Vector2.ONE*.24
            stamp.mesh=shape
            var mat:=ShaderMaterial.new()
            mat.shader=SHADER
            mat.set_shader_parameter("dimensions",shape.size)
            stamp.material_override=mat
            stamp.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            stage.add_child(stamp)
            marks[id]=stamp
        var pose:Transform3D=stage.nodes[id].global_transform
        pose.origin+=pose.basis.y*.029
        marks[id].transform=pose


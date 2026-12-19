extends Node
## A second camera into the active world, next to a native work surface.
## The player, furniture, weather and simulation are still the same instances.
const U=preload("res://ui/paint.gd")
const GAP=10.
const MINIMUM=338.
const MAXIMUM=680.
var app
var db
var stage
var room
var surface:=""
var showing:=false
var enabled:=false
var width:=464.
var active_desk:=""
var seat:=""
var handle:Panel
var panel:Control
var picture:TextureRect
var camera:Camera3D
var view:SubViewport
var toggle_button:Button
var seat_button:Button
var mirror:Button
var help:Label
var drag_at:=Vector2.INF
var drag_button:=MOUSE_BUTTON_NONE
var resizing:=false
var hovering:=false

func setup(controller):
    app=controller;db=app.db;stage=app.stage
    app.screen_change.connect(_change)
    set_process(false)

func control(parent:Control)->Button:
    return U.round_btn(parent,"island","Show the island while working",toggle,U.TOOL,U.GHOST,U.WHITE)

func bind_work(surface_name:String,button:Button):
    surface=surface_name
    toggle_button=button
    room=app.modules[surface]
    enabled=db.project().get("t3_island",true) if surface=="t3" else db.project().get("island_view",false)
    if surface=="t3":width=clampf(float(db.project().get("t3_width",464.)),MINIMUM,8192.)
    else:width=clampf(float(db.project().get("island_width",464.)),MINIMUM,MAXIMUM)
    var parent:Control=room.dock.get_parent()
    parent.resized.connect(_resized)
    layout()
    refresh_native()

func _change(_before:String,_after:String):
    if not surface:return
    _clear()
    surface=""
    toggle_button=null
    room=null

func _clear():
    stage.work_view.clear()
    if showing:app.modules.screens.stop_mirror()
    showing=false
    set_process(false)
    resizing=false
    drag_at=Vector2.INF
    drag_button=MOUSE_BUTTON_NONE
    hovering=false
    if is_instance_valid(panel):
        # Stop rendering immediately, even if the UI is still waiting to be freed.
        view.render_target_update_mode=SubViewport.UPDATE_DISABLED
        picture.texture=null
        panel.hide()
        panel.queue_free()
    panel=null
    view=null
    camera=null
    handle=null
    active_desk=""
    seat=""

func _resized():
    if surface and is_instance_valid(room.dock):layout()

func toggle():
    if not surface:return
    if enabled and not showing:
        # Make room if another temporary tool is in front of the island.
        if app.modules.studio.prompt.desk.active():app.modules.studio.prompt.desk.close()
        if surface=="browser":
            if room.side:room.panel("")
            if room.paired:room.toggle_split()
            if room.compare.active():room.compare.stop()
    else:
        enabled=not enabled
        if surface=="t3":db.project().t3_island=enabled
        else:db.project().island_view=enabled
        db.persist("projects",db.projects)
    layout()
    refresh_native()

func layout():
    if not surface or not is_instance_valid(room.dock) or not is_instance_valid(toggle_button):return
    var slot:Control=room.dock
    var free_width:float=slot.size.x+slot.offset_left
    var position:float=clampf(width,MINIMUM,_width_limit())
    # Preserve a usable area for the current website or editor after any resize.
    var ratio:float=float(app.get_window().size.x)/maxf(slot.get_parent().size.x,1.)
    var min_pixels:=900. if surface=="t3" else 635.
    var spare:float=free_width-maxf(785.,min_pixels/maxf(.3,ratio))-GAP
    var enough:bool=enabled and spare>=MINIMUM
    if surface=="browser" and (room.browser_full or room.split_pane.visible):enough=false
    if enough:
        position=minf(position,floorf(spare))
        if not showing:_build(slot.get_parent())
        panel.offset_top=slot.offset_top
        panel.offset_right=position+GAP
        slot.offset_left=position+GAP
        _pixels()
    else:
        slot.offset_left=0.
        if showing:_clear()
    if surface=="t3":
        toggle_button.visible=spare>=MINIMUM
    toggle_button.add_theme_stylebox_override("normal",U.plate(U.TEAL if showing else U.GHOST,U.R_CARD))
    toggle_button.tooltip_text="Hide island view" if showing else ("Return to island view" if enabled else "Show the island while working")

func refresh_native():
    if surface=="browser":
        if room.state.visible:room.command("resize")
        if room.empty:room._fit_home()
    elif surface=="editor" and room.showing:room.command("resize")

func _build(parent:Control):
    showing=true
    panel=U.layer(parent)
    panel.name="IslandView"
    panel.anchor_right=0.
    panel.clip_contents=true
    panel.mouse_filter=Control.MOUSE_FILTER_STOP
    view=SubViewport.new()
    view.name="LiveWorld"
    view.world_3d=app.get_viewport().world_3d
    view.msaa_3d=app.get_viewport().msaa_3d
    view.screen_space_aa=app.get_viewport().screen_space_aa
    view.gui_disable_input=true
    view.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE
    panel.add_child(view)
    camera=Camera3D.new()
    camera.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
    camera.fov=stage.camera.fov
    camera.near=stage.camera.near
    camera.far=stage.camera.far
    camera.attributes=stage.camera.attributes
    view.add_child(camera)
    camera.current=true
    camera.global_transform=stage.camera.global_transform
    picture=TextureRect.new()
    picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    picture.texture=view.get_texture()
    U.fill(U.attach(panel,picture))
    picture.offset_right=-GAP
    picture.gui_input.connect(_input_view)
    picture.resized.connect(_pixels)
    picture.mouse_entered.connect(func():hovering=true)
    picture.mouse_exited.connect(func():hovering=false)
    handle=U.panel(panel,U.DARK,0)
    U.fill(handle)
    handle.anchor_left=1.
    handle.offset_left=-GAP
    handle.mouse_filter=Control.MOUSE_FILTER_STOP
    handle.mouse_default_cursor_shape=Control.CURSOR_HSIZE
    handle.gui_input.connect(_handle)
    handle.tooltip_text="Drag to resize the island"
    U.anchor(U.panel(handle,U.MINT,U.R_TRACK),Control.PRESET_CENTER,Vector2(4,58))
    var top=U.row(picture,U.SNUG)
    U.fill(top,U.LG)
    top.anchor_bottom=0.
    top.offset_bottom=57.
    var tag=U.sheet(top,&"island_view.build_panel",U.R_CARD,U.MD,U.XXS)
    U.stretch(tag)
    var place=U.row(tag,U.SNUG)
    U.glyph(place,"location",U.ICON_MD,U.SUN)
    U.trim(U.txt(place,db.title(db.area),U.SMALL,U.WHITE,U.HEAVY))
    U.round_btn(top,"home","Return to the island",app.close_all,U.TOOL,U.PAPER,U.PINE)
    var bottom=U.col(picture,U.SM,BoxContainer.ALIGNMENT_END)
    U.fill(bottom,U.LG)
    bottom.anchor_top=1.
    bottom.offset_top=-110.
    help=U.trim(U.txt(bottom,"",U.SMALL,U.WHITE,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
    help.mouse_filter=Control.MOUSE_FILTER_IGNORE
    U.over_world(help)
    var line=U.row(bottom,U.SNUG,BoxContainer.ALIGNMENT_CENTER)
    seat_button=U.button(line,"Take a seat",_seat,U.PAPER,U.INK,"laptop",U.TOOL)
    mirror=U.button(line,"Mirror",_mirror,U.PAPER,U.INK,"eye",U.TOOL)
    mirror.tooltip_text="Mirror this view onto the nearby computer until you leave or change tabs"
    U.round_btn(line,"camera","Reset view",_reset,U.ACTION,U.PAPER,U.INK)
    _choose_desk()
    _reset()
    set_process(true)

func _choose_desk():
    active_desk=""
    seat=""
    # Prefer the occupied chair, then the closest available computer.
    var best=INF
    for id in stage.nodes:
        var o=db.objects.get(id,{})
        if o.get("kind","")!="computer" or o.get("project","")!=db.active:continue
        var node:Node3D=stage.nodes[id]
        var occupied:bool=db.objects.get(stage.sit,{}).get("computer","")==id
        var d:float=-1. if occupied else node.position.distance_squared_to(stage.player.position)
        if surface=="t3" and room.computer_id==id:d=-2.
        if d<best:
            active_desk=id
            best=d
    if active_desk:
        for id in stage.nodes:
            var item:Dictionary=db.objects.get(id,{})
            if item.get("computer","")==active_desk and item.kind in ["desk_chair","chair"]:
                seat=id
                break
    seat_button.visible=not seat.is_empty() or not stage.sit.is_empty()
    seat_button.text="Stand up" if stage.sit else "Take a seat"
    mirror.visible=not active_desk.is_empty() and (surface!="t3" or room.joined)
    if surface=="t3":mirror.tooltip_text="Show this live app on the selected computer until you leave the desk"

func _reset():
    var seated:bool=not stage.sit.is_empty()
    var direction:float=stage.player.rotation.y+.54
    if seated and seat==stage.sit and stage.nodes.has(active_desk):
        # Use the monitor's actual world rotation. An angled chair points
        # toward the keyboard, so aiming from its front would hide the screen.
        direction=stage.nodes[active_desk].rotation.y-.975
    stage.work_view={"yaw":direction,"pitch":24. if seated else 19.,"distance":6.28 if seated else 6.45}

func _seat():
    if stage.sit:
        stage.stand()
        _seat_view()
    elif seat and stage.nodes.has(seat):app.approach(seat,_sit_here.bind(seat),Vector2.INF,0)

func _sit_here(slot:int,id:String):
    stage.settle(id,true,slot)
    _seat_view()

func _seat_view():
    _choose_desk()
    _reset()

func _mirror():
    if app.modules.screens.mirroring():
        app.modules.screens.stop_mirror()
    elif active_desk:
        app.modules.screens.start_mirror(surface,active_desk)

func _pixels():
    if not showing or not is_instance_valid(picture) or not is_instance_valid(view):return
    var pixels:Vector2i=U.pixel_rect(picture).size
    if pixels.x<2 or pixels.y<2:return
    if view.size!=pixels:view.size=pixels

func _process(_dt):
    if not showing:return
    camera.global_transform=stage.camera.global_transform
    if surface=="t3":mirror.visible=not active_desk.is_empty() and room.joined and room.live_texture!=null
    var live:bool=app.modules.screens.mirroring()
    var label="Stop" if live else "Mirror"
    if mirror.text!=label:
        mirror.text=label
        mirror.add_theme_stylebox_override("normal",U.plate(U.SUN if live else U.PAPER,U.R_CONTROL,U.GAP))
    var info=""
    if hovering:
        var id=_pick(picture.get_local_mouse_position())
        info=app.label_for(id) if id else "Right drag to orbit   ·   Scroll to zoom"
        picture.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND if id else Control.CURSOR_ARROW
    elif live:info="Mirroring to "+db.title(active_desk)
    if help.text!=info:help.text=info

func _pick(pos:Vector2)->String:
    if not showing or picture.size.x<1. or picture.size.y<1.:return ""
    return stage.pick(pos*Vector2(view.size)/picture.size,"",[],camera)

func _input_view(event:InputEvent):
    if not showing:return
    var profile:Dictionary=stage.work_view
    if event is InputEventMouseButton:
        if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
            if event.pressed:
                drag_at=event.position
                drag_button=event.button_index
            elif drag_button==event.button_index:
                drag_button=MOUSE_BUTTON_NONE
                if drag_at.distance_to(event.position)>app.orbit_drag_threshold:return
                var id:=_pick(event.position)
                if event.button_index==MOUSE_BUTTON_RIGHT:
                    if db.objects.has(id):app.open("item",{"id":id})
                elif id:app.click_world(id,event.position*Vector2(view.size)/picture.size,camera)
        elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
            profile.distance=clampf(profile.distance*(1.12 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else .89),3.15,18.)
        elif event.pressed and event.button_index==MOUSE_BUTTON_MIDDLE:_reset()
    elif event is InputEventMouseMotion and drag_button!=MOUSE_BUTTON_NONE:
        # Crossing the threshold consumes the click even if the drag returns.
        if drag_at.distance_to(event.position)>app.orbit_drag_threshold:drag_at=Vector2.INF
        if drag_button==MOUSE_BUTTON_RIGHT and event.button_mask&MOUSE_BUTTON_MASK_RIGHT:
            profile.yaw-=event.relative.x*.011
            profile.pitch=clampf(profile.pitch+event.relative.y*.19,8.,61.)

func _width_limit()->float:
    if surface!="t3" or not is_instance_valid(room.dock):return MAXIMUM
    var size:float=room.dock.get_parent().size.x
    var scale:=float(app.get_window().size.x)/maxf(1.,size)
    return maxf(MINIMUM,size-GAP-maxf(785.,900./maxf(.3,scale)))

func from_native_edge(app_pixels:int):
    if surface!="t3" or not showing or resizing or not is_instance_valid(room.dock):return
    var full:float=room.dock.get_parent().size.x
    var scale:=float(app.get_window().size.x)/maxf(1.,full)
    width=clampf(roundf(full-GAP-app_pixels/maxf(scale,.3)),MINIMUM,_width_limit())
    layout()

func store_width():
    var key:="t3_width" if surface=="t3" else "island_width"
    if db.project().get(key)!=width:
        db.project()[key]=width
        db.persist("projects",db.projects)

func _handle(event:InputEvent):
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        if not event.pressed and resizing:
            store_width()
        resizing=event.pressed
    if resizing and event is InputEventMouseMotion and event.button_mask&MOUSE_BUTTON_MASK_LEFT:
        width=clampf(picture.size.x+event.relative.x,MINIMUM,_width_limit())
        layout()
        refresh_native()


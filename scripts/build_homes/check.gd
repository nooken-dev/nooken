extends "res://qa/ui_test.gd"
## Run with node tests/run-windows.mjs build_homes [--compact]. A separate
## scratch island is also supported when regenerating the artwork.

func exercise():
    if OS.get_environment("PUFFIN_QA_PROFILES").is_absolute_path():
        OUT=OUT.path_join("build_homes")
        if DirAccess.make_dir_recursive_absolute(OUT) != OK:
            push_error("Cannot create the build homes capture directory")
            quit(1)
            return
        await boot()
    else:
        OUT=ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")+"/"
        if not OUT.ends_with("/target/godot/build_homes/"):
            push_error("Run node tests/run-windows.mjs build_homes or use a scratch project")
            quit(1)
            return
        await boot(OUT+"profile-"+str(Time.get_ticks_usec())+str(randi()))
    await keyboard(KEY_B)
    await create_timer(.4).timeout
    var b=game.builder
    var cards=game.build_ui
    var stage=game.stage
    var suffix="_compact" if root.size.x<1200 else ""
    await capture("builder"+suffix)
    await grid_checks(b,cards,suffix)
    check(preview(cards,"project_home",0),"Furnished study appears in the Homes strip")
    check(preview(cards,"room",3),"Quick room uses a cutaway")
    check(preview(cards,"house",4),"Empty cottage uses the exterior")
    await click(cards.buttons.room)
    await capture("room"+suffix)
    var panel=top_panel(cards,cards.buttons.swatch_0)
    var tray=top_panel(cards,cards.buttons.room)
    check(panel.end.y+8.<=tray.position.y,"Room controls clear the catalog")
    var original=db.revision
    stage.plan_center=Vector2(17.,13.)
    stage.snap_view()
    var edge=stage.camera.unproject_position(Vector3(18.,0.,13.))
    b.motion(edge)
    var issue=b.reason
    check(b.ghosts.visible and issue!="" and cards.hint.text==issue,"Show why a visible room crosses the island limit")
    b.motion(edge,true)
    check(neutral(cards) and not b.patch,"Leave an invalid plot for the controls without leaving its reason or floor preview")
    b.motion(edge)
    check(b.ghosts.visible and b.reason==issue and cards.hint.text==issue,"Revalidate the same tile when returning")
    b.motion(Vector2(-200.,100.))
    check(neutral(cards),"Moving out of the window leaves a neutral hint")
    stage.plan_center=Vector2(14.,6.)
    stage.snap_view()
    var open=stage.camera.unproject_position(Vector3(14.,0.,6.))
    b.motion(open)
    check(b.ghosts.visible and not b.reason and b.patch.get("tiles",{}).size()==16,"Preview a valid 4 by 4 room and floor")
    b.motion(open,true)
    check(neutral(cards) and not b.patch and db.revision==original,"Crossing the controls leaves the real floor untouched")
    b.motion(open)
    check(b.ghosts.visible and not b.reason and b.patch.get("tiles",{}).size()==16,"Restoring the same room restores its floor")
    b.choose("house")
    await process_frame
    b.motion(edge)
    b.motion(edge,true)
    check(neutral(cards),"Empty cottage hides both its ghost and previous reason")
    b.choose("path")
    await process_frame
    b.motion(open)
    check(b.patch.has("tiles"),"Preview a tile")
    b.motion(open,true)
    check(neutral(cards) and not b.patch and db.revision==original,"Tile preview is transient")
    b.choose("project_home")
    await create_timer(.6).timeout
    b.motion(open,true)
    check(b.ghosts.visible and not b.reason and not cards.buttons.PlaceHome.disabled,"The centered furnished home stays actionable from its controls")
    await click(cards.buttons.NextPlan)
    await click(cards.buttons.swatch_2)
    await capture("workshop"+suffix)
    check(preview(cards,"project_home",1,2) and preview(cards,"room",3,2) and preview(cards,"house",4,2),"Workshop and neighboring tiles reflect the finish")
    await click(cards.buttons.NextPlan)
    await capture("media"+suffix)
    check(preview(cards,"project_home",2,2),"Media room preview follows its plan")
    cards.start_search()
    await create_timer(.24).timeout
    cards._query("house")
    await process_frame
    check(preview(cards,"house",4,2) and preview(cards,"room",3,2),"Search uses the same previews")
    await search_checks(b,cards,suffix)
    check(db.revision==original,"No preview edits the profile")
    await done()


func top_panel(cards,node:Control)->Rect2:
    while node.get_parent()!=cards.root:
        node=node.get_parent()
    return node.get_global_rect()


func grid_checks(b,cards,suffix:String):
    var grid=b.lines.material_override
    check(is_equal_approx(grid.get_shader_parameter("spacing"),.25),"First grid shows the default 25 cm snap")
    await keyboard(KEY_G)
    await capture("fine"+suffix)
    check(cards.buttons.Grid.text=="Fine · 5 cm" and "25 cm" in cards.buttons.Grid.tooltip_text,"Fine mode explains its guide spacing")
    check(is_equal_approx(grid.get_shader_parameter("spacing"),.25),"Fine mode avoids dense grid aliasing")
    var test=Vector2(.171,-.129)
    check(b.snap(test,"desk",0.,false).is_equal_approx(Vector2(.15,-.15)),"Fine mode snaps furniture every five centimeters")
    check(b.snap(test,"desk",0.,true).is_equal_approx(Vector2(.17,-.13)),"Shift refines furniture placement to one centimeter")
    check(b.snap(test,"wall",0.,false).is_equal_approx(Vector2(1.,0.)),"Walls keep their two-meter joins in fine mode")
    await keyboard(KEY_ESCAPE)
    grid.set_shader_parameter("spacing",.5)
    await keyboard(KEY_B)
    await create_timer(.22).timeout
    check(is_equal_approx(grid.get_shader_parameter("spacing"),.25) and cards.buttons.Grid.text=="Fine · 5 cm","Reopening Builder restores the fine snap and grid")
    await click(cards.buttons.Grid)
    check(is_equal_approx(grid.get_shader_parameter("spacing"),.5),"Cycle from fine to half-meter guides")
    await keyboard(KEY_G)
    check(is_equal_approx(grid.get_shader_parameter("spacing"),.25),"Cycle back to quarter-meter guides")


func search_checks(b,cards,suffix:String):
    for pair in [["oak workbench","desk"],["workbench","desk"],["usb","usb"],["radio","radio"],
            ["keyboard","keyboard"],["desk_chair","desk_chair"],
            ["wall cinema","wall_cinema"],["stream","water"],["desk","workbench"]]:
        cards.find_box.text=pair[0]
        cards.find_box.text_changed.emit(pair[0])
        check(not cards.visible_choices.is_empty() and cards.visible_choices.front()==pair[1],"Best match for "+pair[0])
    await capture("desk"+suffix)
    check(cards.visible_choices.slice(0,2)==["workbench","desk"] and "keypad" not in cards.visible_choices,"Builder finds both desks without offering a keypad")
    cards.find_box.grab_focus()
    await keyboard(KEY_ENTER)
    check(b.kind=="workbench","Enter picks the Maker desk")


func neutral(cards)->bool:
    var b=game.builder
    return not b.ghosts.visible and not b.reason and cards.hint.text==cards.INSTRUCTIONS[b.mode]


func preview(cards,id:String,column:int,style:=0)->bool:
    if not cards.buttons.has(id) or not is_instance_valid(cards.buttons[id]):return false
    var tile=cards.buttons[id]
    if not tile.tooltip_text.contains(cards.HOME_HELP[id]):return false
    var images=tile.find_children("*","TextureRect",true,false)
    if not images:return false
    var thumb=images.front().texture
    return thumb is AtlasTexture and thumb.atlas==cards.HOME_PREVIEWS and thumb.region==Rect2(Vector2(column,style)*cards.HOME_CELL,cards.HOME_CELL)

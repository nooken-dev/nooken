extends "res://qa/ui_test.gd"
## Use a disposable profile. Run with a renderer to check the animation itself.
const World := preload("res://desktop/agent_world.gd")

func exercise():
    await boot()
    var stage = game.stage
    var spell = stage.vanish
    game.set_process(false)
    stage.arrive("bay",Vector2(-1.61,9.35),1.52)
    var table := World.call_tool(game,"puffin_build",{"kind":"table","x":0.,"z":9.25})
    var pot := World.call_tool(game,"puffin_build",{"kind":"plant","on":table.id,"x":.37,"z":0.})
    var id: String = World.placed(db,table.id).id
    var mounted: String = World.placed(db,pot.id).id
    stage.frame_screens(0.,Vector3(-.2,.88,9.25),5.,16.)
    await process_frame
    var plan := World.call_tool(game,"puffin_despawn",{"id":table.id,"preview":true})
    check(plan.pieces==2 and not spell.is_processing() and stage.nodes.has(id),"Preview leaves both pieces at rest")
    var removal := World.call_tool(game,"puffin_despawn",{"id":table.id})
    check(removal.saved and not stage.nodes.has(id) and not stage.boxes.has(mounted),"Remove pick targets immediately")
    var rendered := DisplayServer.get_name()!="headless"
    check(spell._live.size()==(2 if rendered else 0),"Animate visible pieces only on a display")
    var undo := World.call_tool(game,"puffin_history",{"action":"undo"})
    check(undo.can_redo and stage.nodes.has(id) and stage.nodes.has(mounted) and not spell._live,
        "Undo replaces the fading pieces immediately")
    var redo := World.call_tool(game,"puffin_history",{"action":"redo"})
    check(redo.can_undo and spell.is_processing()==rendered,"Redo plays the effect again")
    if rendered:
        spell._process(.58)
        var entry: Dictionary = spell._live[id]
        check(entry.pivot.position.y>entry.center.y and entry.prop.scale.x<entry.rest.basis.get_scale().x,
            "The table rises and contracts")
        check(entry.sparks.get_shader_parameter("phase")>0.,"The ribbons follow the same clock")
        # Draw the effect and let the real frame loop retire it. Jumping
        # straight to shutdown can race cold Vulkan pipeline compilation.
        await RenderingServer.frame_post_draw
        await create_timer(1.8).timeout
        check(not spell._live and not spell.is_processing(),"The rendered spell finishes on its own")
        undo = World.call_tool(game,"puffin_history",{"action":"undo"})
        check(undo.can_redo and stage.nodes.has(mounted),"Undo after landing restores the mounted piece")
        await RenderingServer.frame_post_draw
        redo = World.call_tool(game,"puffin_history",{"action":"redo"})
        check(redo.can_undo and spell._live.size()==2,"Replay both pieces after the first effect has finished")
        await create_timer(2.2).timeout
        await RenderingServer.frame_post_draw
    check(not spell._live and not spell.is_processing(),"No idle effect work")
    await done()

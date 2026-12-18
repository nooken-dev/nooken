extends "res://qa/desktop_shortcuts.gd"
## Exercise actual desktop windows. Page scripts only report state and
## provide local test links. No browser automation API or host input.
const SOURCE := "Bay ★ 海 123"


func describe() -> void:
    for id: int in feeds.clients:
        var info: Dictionary = feeds.info(id)
        print("Surface ",id," ",info.get("state")," ",info.get("title")," ",info.get("width"),"×",info.get("height"),
            " focus ",id==feeds.active," transient ", info.has("parent")," modal ",info.get("modal")," resize ",info.get("resizable"))


func new_slot(old: Array[int], kind: String, label: String) -> int:
    var until := Time.get_ticks_msec() + 6000
    while Time.get_ticks_msec() < until:
        var id: int = feeds.active
        if id >= 0 and id not in old and feeds.info(id).get("kind") == kind and feeds.info(id).get("state") == "live":
            await pause(.4)
            check(true,label)
            return id
        await pause(.04)
    describe()
    check(false,label)
    await shot("missing-window")
    return -1


func wait_closed(id: int, other: int) -> void:
    var start := Time.get_ticks_msec()
    while Time.get_ticks_msec() - start < 4500:
        if feeds.info(id).get("state","closed") == "closed" and feeds.active == other: break
        await pause(.06)
    print("Close to focus ",Time.get_ticks_msec()-start," ms")
    check(feeds.info(id).get("state","closed") == "closed" and feeds.active==other,"Closing one window focuses its surviving sibling or owner")


func drive(from: Vector2, to: Vector2, steps := 25, preview := "") -> void:
    for i in steps+1:
        var at := from.lerp(to, float(i)/steps)
        var e := InputEventMouseMotion.new()
        e.position = at
        e.global_position = at
        e.button_mask = MOUSE_BUTTON_MASK_LEFT if i else 0
        e.relative = (to-from)/steps if i else Vector2.ZERO
        root.push_input(e,true)
        await process_frame
        if not i:
            await _button(at,MOUSE_BUTTON_LEFT,true)
            await pause(.08)
        await pause(.012)
    await pause(.12)
    if preview:
        var icon = feeds.cursor._drag
        if preview == "drag-between":
            check(not is_instance_valid(icon) or not icon.visible or icon.texture.get_width()<=64,
                "Chrome replaces its preview when the destination accepts the tab")
        else:
            check(is_instance_valid(icon) and icon.visible and icon.texture.get_width()>64,"Native tab preview follows the drag")
        await shot(preview)
    await _button(to,MOUSE_BUTTON_LEFT,false)
    await pause(.2)


func page_click(id: int, fraction: Vector2) -> void:
    var view = space.views[id]
    await hit(view.point_for(Vector2(view.source.size)*fraction))
    await pause(.18)


func files(id: int) -> bool:
    var token: String = feeds.info(id).token
    await chord(KEY_O,CTRL)
    var until := Time.get_ticks_msec()+4000
    while not game._choosing_file() and Time.get_ticks_msec()<until: await pause(.04)
    if not game._choosing_file():
        describe()
        check(false,"Chrome file portal after detaching")
        return false
    var picker = preload("res://qa/picker_controls.gd")
    if not await picker.ready(self): return false
    var owner: Dictionary = game.file_picker._portal
    check(owner.get("slot")==id and owner.get("token")==token,"Files belongs to the active tab window")
    var dialog = game.file_picker
    var start: Vector2 = dialog._frame.position
    var title: Vector2 = dialog._header.get_global_rect().get_center()
    await drive(title,title+Vector2(-62,32),6)
    check(dialog._frame.position.distance_to(start+Vector2(-62,32))<2.,
        "A browser file prompt moves independently by its caption")
    var moved: Vector2 = dialog._frame.position
    var edge: Vector2 = dialog._frame.get_global_rect().end - Vector2(4,4)
    var pixels: Vector2i = dialog.pixels
    await drive(edge,edge-Vector2(130,77),9)
    until = Time.get_ticks_msec()+2200
    while dialog.pixels!=dialog._target() and Time.get_ticks_msec()<until: await pause(.04)
    check(dialog.pixels==dialog._target() and dialog.pixels.x<pixels.x and dialog.pixels.y<pixels.y and
        dialog._frame.position.distance_to(moved)<2. and dialog.surface.texture.get_size()==Vector2(dialog.pixels),
        "Dragging the corner resizes the real Files client at the same position")
    if not await tap_named(game.file_picker,"CancelPicker"): return false
    if not await picker.closed(self): return false
    await pause(.3)
    check(feeds.active==id,"Picker returns to the exact same Chrome window")
    return true


func run_desks():
    space.launch("chrome","shore")
    var browser := await ready_slot("chrome","shore")
    if browser < 0: return
    var base: Dictionary = feeds.info(browser).duplicate()
    check(await title_has(browser,"Island ·"),"Local fixture in Chrome")
    await page_click(browser,Vector2(.21,.83))
    check(await title_has(browser,"tab ·",3.),"Local link opens a second tab")
    await shot("tabs")
    var original = space.views[browser]
    # Chrome can consume the first press to activate a background tab while
    # the strip is animating. Confirm the intended tab before tearing it off.
    var tab: Vector2 = original.point_for(Vector2(135,20))
    await hit(tab)
    check(await title_has(browser,"Island ·",3.),"Select the original tab before detaching it")
    await drive(tab,original.point_for(Vector2(508,327)),25,"drag-preview")
    var tear := await new_slot([browser],"chrome","Dragging a real tab creates an independent window")
    if tear < 0: return
    check(not is_instance_valid(feeds.cursor._drag) or not feeds.cursor._drag.visible,"Preview disappears on drop")
    var page: Dictionary = feeds.info(tear)
    describe()
    check(page.opener == base.token and page.token != base.token and page.get("pid") == base.get("pid") and
        page.instance == base.instance and page.computer == base.computer,"Different tokens share the original process, profile and computer")
    check(await title_has(tear,"Island ·",3.) and await title_has(browser,"tab ·",2.),"Each texture follows the right Chrome page")
    var child = space.views[tear]
    check(child.visible and original.visible and not child.bounds.intersects(original.bounds),"Dwindle tiles a torn-off tab beside the original")
    check(feeds.texture(tear) != feeds.texture(browser),"Two independently uploaded frame buffers")
    await shot("tiles")
    var a = space.dock._tasks[browser].get_meta("window_label",null)
    var b = space.dock._tasks[tear].get_meta("window_label",null)
    check(not a or not b or a.text != b.text,"Wide dock entries distinguish same-profile windows by title")
    var find = game.modules.quick_find
    find.index.rebuild(game)
    var idx: Array = find.index.find("chrome","Windows")
    check(idx.any(func(i):return i.get("token")==base.token) and idx.any(func(i):return i.get("token")==page.token),
        "Quick Find lists both windows with their own tokens")
    await page_click(tear,Vector2(.5,.52))
    await chord(KEY_A,CTRL)
    await keyboard(KEY_KP_2)
    check(await title_has(tear,"· 2",3.) and await title_has(browser,SOURCE,2.),"Typing changes only the focused sibling")
    await page_click(tear,Vector2(.21,.83))
    check(await title_has(tear,"tab ·",3.),"Second tab in the detached window")
    await page_click(tear,Vector2(.4,.50))
    await chord(KEY_A,CTRL)
    await keyboard(KEY_KP_7)
    check(await title_has(tear,"· 7",2.),"Label a tab for the return trip")
    await drive(child.point_for(Vector2(353,24)),original.point_for(Vector2(302,24)),35,"drag-between")
    var transferred := await title_has(browser,"· 7",2.) and await title_has(tear,"· 2",2.)
    check(transferred and space.ids("shore").size()==2,"Drop a held tab on another window in the same profile")
    if not transferred:
        describe()
        await shot("drop-error")
        return
    check(feeds.active==browser,"The accepted destination receives keyboard focus")
    await pause(.24)
    await chord(KEY_W,CTRL)
    check(await title_has(browser,SOURCE,2.),"Close just the transferred tab")
    space.open_view(tear)
    await pause(.35)
    if not await files(tear): return
    space.set_layout("floating")
    await pause(.7)
    var before: Rect2 = original.bounds
    var first: Rect2 = child.bounds
    var bar: Vector2 = (first.position + Vector2(86.,14.))/child.density
    await drive(bar,bar+Vector2(116,52),10)
    check(child.bounds.position != first.position and original.bounds == before,"Moving the detached tab leaves its sibling still")
    var pixels: Vector2i = child.source.size
    var corner: Vector2 = child.bounds.end / child.density
    await drive(corner,corner-Vector2(185.,100.),10)
    await pause(.45)
    check(child.source.size != pixels and original.bounds == before,"Native resize targets the correct Chrome window")
    await shot("floating")
    space.minimize(tear)
    await pause(.35)
    check(space.hidden(tear) and not space.hidden(browser) and feeds.active==browser,"Minimize does not minimize the whole profile")
    if not await tap_named(space,"Window"+str(tear)): return
    check(feeds.active==tear and feeds.info(tear).token==page.token,"Shelf restores the exact detached tab")
    space.open_view(browser)
    await pause(.4)
    await chord(KEY_W,CTRL)
    await wait_closed(browser,tear)
    await page_click(tear,Vector2(.5,.5))
    await chord(KEY_A,CTRL)
    await keyboard(KEY_KP_9)
    check(await title_has(tear,"· 9",3.),"Detached window still accepts input after the original closes")
    if not await files(tear): return
    await chord(KEY_N,CTRL)
    var later := await new_slot([tear],"chrome","Ctrl+N can create another window after the original closed")
    if later < 0: return
    await chord(KEY_W,CTRL)
    await wait_closed(later,tear)
    space.set_layout("dwindle")
    space.launch("editor","shore")
    var ed := await ready_slot("editor","shore")
    if ed < 0: return
    await keyboard(KEY_P)
    await pause(.4)
    await chord(KEY_W,CTRL)
    var prompt := await new_slot([tear,ed],"editor","An unsaved editor document opens its own confirmation window")
    if prompt < 0: return
    describe()
    check(feeds.info(prompt).get("parent")==feeds.info(ed).token and not space.tiles.is_tile(prompt),"A transient floats over its parent without stealing its tile")
    await shot("dialog")
    var modal = space.views[prompt]
    var prompt_before: Rect2 = modal.bounds
    var owner_before: Rect2 = space.views[ed].bounds
    bar = (modal.bounds.position+Vector2(99.,14.))/modal.density
    await drive(bar,bar+Vector2(-155.,132.),8)
    check(prompt_before.position != modal.bounds.position and owner_before == space.views[ed].bounds,"Moving a native dialog leaves its parent in place")
    await page_click(ed,Vector2(.20,.19))
    check(feeds.active==prompt and not feeds.info(prompt).resizable,"A blocked parent brings its fixed confirmation back to the front")
    await keyboard(KEY_ESCAPE)
    await wait_closed(prompt,ed)
    check(await title_has(ed,"*",2.),"Cancelling keeps the unsaved editor alive")
    await keyboard(KEY_BACKSPACE)
    await pause(.3)

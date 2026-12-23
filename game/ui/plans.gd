extends Node
const U=preload("res://ui/paint.gd")
var app
var db
var ui
var name_box:LineEdit
var submit:Button
var context:Dictionary={}

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.merge({"name_layout":name_layout,"my_layouts":my_layouts,"remove_layout":remove_layout})

func library():
    if app.mode=="build":
        context=app.builder.context()
        app.args={"restore":context}
    else:context={}
    app.open("my_layouts")

func name_layout(p:Dictionary):
    var plan=p.plan
    var edit:bool=plan.has("uid")
    var box=ui.window("Rename layout" if edit else "Save layout",700,499,"Use this arrangement in another room or work corner.")
    var stack=U.col(U.sheet(box,U.SEA,U.R_CARD,U.LG,U.MD),U.XS)
    var icons=U.row(stack,U.SNUG,BoxContainer.ALIGNMENT_CENTER)
    for obj in plan.pieces.slice(0,6):U.texture(icons,U.Art.icon(obj.kind,int(obj.style)),83,79)
    var row=U.row(stack,U.SM,BoxContainer.ALIGNMENT_CENTER)
    U.badge(row,L10n.text("%d pieces")%plan.pieces.size(),U.WHITE,U.DARK)
    if plan.yard:U.badge(row,L10n.text("Outdoors"),U.WHITE,U.DARK)
    if plan.omitted>0:U.badge(row,L10n.text("%d items stay behind")%plan.omitted,U.WHITE,U.DARK)
    U.wrap(U.txt(box,L10n.text("Computers open the active project. Files, web links and device connections stay with their originals."),U.SMALL,U.SOFT,U.REGULAR))
    name_box=U.input(box,L10n.text("Name the layout"),plan.name)
    name_box.max_length=48
    name_box.text_submitted.connect(func(_s):_save(plan))
    U.gap(box)
    var foot=U.row(box)
    U.button(foot,L10n.text("Cancel"),app.back)
    U.gap(foot)
    submit=U.button(foot,L10n.text("Save name") if edit else L10n.text("Save in Sets"),_save.bind(plan),U.PINE,U.WHITE,"check",U.LARGE)
    name_box.grab_focus()
    name_box.select_all()

func _save(plan:Dictionary):
    var label=name_box.text.strip_edges()
    if not label:app.toast(L10n.text("Give your layout a name."),"help");return
    if plan.has("uid"):
        var old=plan.name
        plan.name=label
        if not db.persist("journal",db.journal):
            plan.name=old
            app.toast(db.warning,"help")
            return
    else:
        var issue:String=app.builder.layouts.save(plan,label)
        if issue:app.toast(issue,"help");return
    app.back()
    if app.mode=="build":
        app.builder.section="Sets"
        app.build_ui.minimized=false
        app.build_ui.scroll_position=0
        app.build_ui.queue()
    app.toast(L10n.text("Saved ")+label+L10n.text(" in Sets."),"check")

func my_layouts(_p:Dictionary):
    var box=ui.window("Your layouts",804,677,"Choose a set to place. Each copy can be edited independently.")
    var list=U.col(U.scroll(box,302),U.SM)
    U.stretch(list)
    var layouts:Array=db.journal.layouts.filter(app.builder.layouts.available)
    if not layouts:
        U.texture(list,U.Art.icon("toolbox",2),156)
        U.txt(list,L10n.text("Start with your favorite pieces"),U.HEADING,U.DARK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
        U.wrap(U.txt(list,L10n.text("Select furniture in Builder. Hold Shift to include more pieces, then press Ctrl + S to save the set here."),U.BODY,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
    for plan in layouts:
        var line=U.row(U.sheet(list,U.WHITE,U.R_CONTROL,U.MD,U.SNUG),U.SM)
        U.texture(line,U.Art.icon(plan.icon,int(plan.style)),83,74)
        var text=U.col(line,U.HAIR)
        U.stretch(text)
        U.trim(U.txt(text,plan.name,U.LEAD,U.DARK,U.HEAVY))
        U.trim(U.txt(text,L10n.text("%d pieces")%plan.pieces.size()+("  ·  Outdoors" if plan.yard else ""),U.SMALL,U.SOFT,U.REGULAR))
        U.round_btn(line,"edit",L10n.text("Rename layout"),app.open.bind("name_layout",{"plan":plan}),U.TOOL)
        U.round_btn(line,"trash",L10n.text("Forget this layout"),app.open.bind("remove_layout",{"plan":plan}),U.TOOL)
        U.button(line,L10n.text("Place"),_use.bind(plan),U.PINE,U.WHITE,"build")
    var end=U.row(box)
    U.button(end,L10n.text("Builder"),app.open.bind("build",{"restore":context}),U.MINT,U.PINE,"build")
    U.gap(end)
    U.button(end,L10n.text("Done"),app.back,U.PINE,U.WHITE,"check")

func _use(plan:Dictionary):
    app.open("build",{"restore":context,"layout":plan})

func remove_layout(p:Dictionary):
    var box=ui.window("Remove this layout?",600,275,p.plan.name)
    U.wrap(U.txt(box,L10n.text("Every placed copy will stay on your island. Only this saved layout will be removed."),U.BODY,U.INK,U.REGULAR))
    U.gap(box)
    var foot=U.row(box)
    U.button(foot,L10n.text("Cancel"),app.back)
    U.gap(foot)
    U.button(foot,L10n.text("Remove layout"),_delete.bind(p.plan),U.CORAL,U.WHITE,"trash")

func _delete(plan:Dictionary):
    var spot:int=db.journal.layouts.find(plan)
    if spot>=0:
        db.journal.layouts.remove_at(spot)
        if not db.persist("journal",db.journal):
            db.journal.layouts.insert(spot,plan)
            app.toast(db.warning,"help")
            return
    app.back()

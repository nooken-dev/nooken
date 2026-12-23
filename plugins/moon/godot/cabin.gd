extends RefCounted
const Parts := preload("res://plugins/external/moon/solids.gd")
const Kit := preload("res://plugins/external/moon/kit.gd")
const Heavens := preload("res://plugins/external/moon/heavens.gd")


class Porthole extends MeshInstance3D:
    func refresh_sky(weather) -> void:
        Heavens.set_weather(material_override,weather)


static func furnish(db, room: String) -> Array:
    var plan := preload("res://runtime/seed.gd").new()
    plan.db = db
    plan.where = room
    plan.add("","bed",4.,-2.4,0.,4)
    plan.add("","sofa",-3.7,-2.18,.22,1)
    plan.add("","rug",-3.,-.32,.22,4)
    plan.add("","plant",-5.,-4.,0.,2)
    plan.station(room+"_control",.1,-3.76,0.,4,db.active)
    plan.add("","shelf",5.28,2.6,-PI*.5,4)
    return plan.items


# Pressure hull sections use the host's normal wall cutaway and floor brush.
static func build(stage, app) -> void:
    var size: Vector2 = stage.db.dimensions(stage.db.area)
    var style: int = stage.db.objects[stage.db.area].style
    var floor_base := Parts.new()
    floor_base.panel(Vector3(0,-.17,0),Vector3(size.x*2.+.32,.34,size.y*2.+.32),3,.13)
    _part(stage,floor_base,style)
    for i in 4:
        var rot := Basis(Vector3.UP,i*PI*.5)
        var span := int(size.x if i%2==0 else size.y)
        var depth := size.y if i%2==0 else size.x
        for j in range(-span+1,span,2):
            var at := rot*Vector3(j,0.,-depth-.1)
            if i==2 and abs(j)==1:
                if j<0: stage._panel("arch",style,Vector2(0.,depth+.08),PI)
                stage._panel("wall",style,Vector2(j*1.5,depth+.08),PI,.5)
                continue
            var bulkhead := Parts.new()
            bulkhead.panel(Vector3(0,1.39,0),Vector3(2.01,2.8,.23),0,.082)
            bulkhead.panel(Vector3(0,.34,.11),Vector3(1.98,.65,.11),3,.055)
            bulkhead.panel(Vector3(0,.72,.128),Vector3(2.,.08,.08),1)
            bulkhead.panel(Vector3(0.,2.62,.026),Vector3(2.,.28,.29),4,.071)
            bulkhead.panel(Vector3(0.,2.6,.18),Vector3(.96,.064,.024),10)
            var axis := Basis(Vector3.RIGHT,PI*.5)
            var centre := Vector3(0.,1.64,.126)
            if abs(j)!=3:
                # Flush lockers, inset air returns and status strips.
                bulkhead.panel(centre,Vector3(1.73,1.46,.075),4,.085)
                for side in [-1,1]:
                    var locker := centre+Vector3(.41*side,0.,.046)
                    bulkhead.panel(locker,Vector3(.8,1.34,.068),0,.065)
                    bulkhead.panel(locker+Vector3(-.24*side,.018,.06),Vector3(.075,.32,.068),3,.033)
                    for level in 3:
                        bulkhead.panel(locker+Vector3(0.,.49-.072*level,.036),Vector3(.45,.032,.012),4)
                    bulkhead.panel(locker+Vector3(0.,-.47,.04),Vector3(.36,.064,.012),2 if side>0 else 3)
                var hull := _part(stage,bulkhead,style)
                hull.transform = Transform3D(rot,at)
                hull.set_meta("normal",Vector2(rot.z.x,rot.z.z))
                continue
            bulkhead.spin(centre,[.57,0.,.57,.046,.52,.117,.45,.117,.42,.025],3,32,axis,1.,false)
            bulkhead.spin(centre,[.5,.109,.5,.132,.46,.132,.45,.115],2,32,axis,1.,false)
            var panel := _part(stage,bulkhead,style)
            panel.transform = Transform3D(rot,at)
            panel.set_meta("normal",Vector2(rot.z.x,rot.z.z))
            var port := Porthole.new()
            port.name = "Porthole"
            var pane := CylinderMesh.new()
            pane.top_radius=.45
            pane.bottom_radius=.45
            pane.height=.01
            port.mesh = pane
            port.transform = Transform3D(axis,centre+Vector3.BACK*.055)
            port.material_override = Heavens.material()
            port.material_override.set_shader_parameter("porthole",true)
            port.material_override.set_shader_parameter("port_yaw",float(i)*PI*.5+(.93 if j>0 else 0.))
            port.refresh_sky(stage.weather)
            app.applied_settings.connect(port.refresh_sky.bind(stage.weather))
            panel.add_child(port)


static func _part(stage, parts, style: int) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.mesh = parts.finish()
    node.material_override = Kit._paint(style)
    stage.room_shell.add_child(node)
    return node

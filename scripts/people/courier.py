"""Fit the Blender courier to the island joints. Executed inside Blender 5.2."""
from collections import defaultdict
from math import pi
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

# Looking at the courier, the island calls screen-left L. In Blender L
# is the actor's own left. The glTF exporter already maps -Y to +Z.
SIDE = {"L": "R", "R": "L"}
FACE = ("Blink.L", "Blink.R", "Lift.L", "Lift.R", "AimX+", "AimX-",
        "AimZ+", "AimZ-", "Laugh", "Ooh", "Focus", "Worry")
GRIPS = ("GripL", "GripR")
# UV2 holds a dye group and a surface finish. Color is the original linear albedo.
DYES = {"Lagoon": 1, "Petrol": 1, "Deep sea": 1, "Vermilion": 2, "Garnet": 2,
        "Dandelion": 3, "Chocolate": 4, "Apricot": 5, "Clementine": 6,
        "Indigo": 7, "Oxford": 7, "Navy": 7}
FINISH = {"Face": 1, "Iris L": 2, "Iris R": 3}
MAPS = {"Face": "courier_face.png", "Iris L": "courier_left.jpg", "Iris R": "courier_right.jpg"}


def finish(material, output):
    brand, detail = (part.strip() for part in material.name.split('/', 1))
    shader = next(n for n in material.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    base = shader.inputs["Base Color"]
    color = tuple(base.default_value)
    pigment = DYES.get(brand, 0)
    surface = FINISH.get(brand, 0)
    if brand == "Courier":
        surface = FINISH.get(detail, 0)
        if detail in MAPS:
            image = base.links[0].from_node.image
            (output / MAPS[detail]).write_bytes(image.packed_file.data)
            color = (1., 1., 1., 1.)
        if detail in ("Face", "matched lip loops"):
            pigment = 5
    if base.is_linked and base.links[0].from_node.type == "VERTEX_COLOR":
        color = None
    return color, ((pigment + .5) / 16., (surface + .5) / 16.)


class Batch:
    """Keep split UVs and skin influences, merging the individual clothing pieces."""
    def __init__(self, shapes=()):
        self.points = []
        self.faces = []
        self.uv = []
        self.finish = []
        self.colors = []
        self.groups = defaultdict(list)
        self.morphs = {key: [] for key in shapes}

    def vertex(self, point, weights, offsets):
        index = len(self.points)
        self.points.append(point)
        for name, weight in weights.items():
            if weight > 0:
                self.groups[name].append((index, weight))
        for name, displacements in self.morphs.items():
            displacements.append(offsets.get(name))
        return index

    def build(self, obj, origin):
        mesh = bpy.data.meshes.new(obj.name)
        obj.data = mesh
        mesh.from_pydata([v - origin for v in self.points], [], self.faces)
        mesh.update()
        assert not mesh.validate(), obj.name
        mesh.polygons.foreach_set('use_smooth', [True] * len(mesh.polygons))
        for name, coords in (("UVMap", self.uv), ("Finish", self.finish)):
            uv = mesh.uv_layers.new(name=name)
            uv.data.foreach_set("uv", [n for pair in coords for n in pair])
        colors = mesh.color_attributes.new(name="Albedo", type="FLOAT_COLOR", domain="CORNER")
        colors.data.foreach_set("color", [n for rgba in self.colors for n in rgba])
        for name, entries in self.groups.items():
            group = obj.vertex_groups.new(name=name)
            unit = [i for i, weight in entries if weight == 1.]
            if unit:
                group.add(unit, 1., 'REPLACE')
            for i, weight in entries:
                if weight != 1.:
                    group.add([i], weight, 'REPLACE')
        if self.morphs:
            obj.shape_key_add(name='Basis')
            for key, offsets in self.morphs.items():
                shape = obj.shape_key_add(name=key.replace(".", "").replace("+", "Pos").replace("-", "Neg"), from_mix=False)
                for i, delta in enumerate(offsets):
                    if delta is not None:
                        shape.data[i].co += delta
        print(obj.name, len(mesh.vertices), "vertices,", sum(len(p.vertices)-2 for p in mesh.polygons), "triangles")


def frame(head, move, scale, origin):
    """Rest-to-rest transform, preserving cross sections when bending the A pose."""
    return Matrix.Translation(origin) @ (move * scale).to_4x4() @ Matrix.Translation(-head)


def bindings(studio, joints):
    bones = studio.data.bones
    body = frame(bones["Hips"].head_local, Matrix.Identity(3), .257, joints["Body"])
    # Align the eyes with the headset.
    head = frame(bones["Head"].head_local, Matrix.Identity(3), .246, joints["Head"] + Vector((0., -.026, -.013)))
    maps = {b.name: ("Body", body) for b in bones}
    for name in ("Head", "Cap", "Plume", "Fringe", "Nape", "Temple.L", "Temple.R"):
        maps[name] = ("Head", head)
    for side in "LR":
        for source, target in (("Thigh", "Thigh"), ("Shin", "Calf"),
                               ("UpperArm", "Arm"), ("Forearm", "Forearm")):
            b = bones[source + "." + side]
            node = target + SIDE[side]
            tip = {"Thigh": "Calf", "Calf": "Foot", "Arm": "Forearm", "Forearm": "Hand"}[target] + SIDE[side]
            axis = joints[tip] - joints[node]
            rotation = (b.tail_local - b.head_local).rotation_difference(axis).to_matrix()
            maps[b.name] = (node, frame(b.head_local, rotation, axis.length / b.length, joints[node]))
        foot = bones["Foot." + side]
        maps[foot.name] = ("Foot" + SIDE[side], frame(foot.head_local, Matrix.Identity(3), .226, joints["Foot" + SIDE[side]]))
        hand = bones["Hand." + side]
        # A rounded palm needs no thumb-side twist at the wrist.
        orientation = (hand.tail_local - hand.head_local).rotation_difference(Vector((0, 0, -1))).to_matrix()
        bind = frame(hand.head_local, orientation, .212, joints["Hand" + SIDE[side]])
        maps[hand.name] = ("Hand" + SIDE[side], bind)
    return maps


def movement(studio, actions, maps, output):
    """Bake IK in chest space. The island owns stride length, footing and gaze."""
    game = Matrix.Rotation(-pi / 2, 3, 'X')
    mirror = Matrix.Diagonal(Vector((-1., 1., 1.)))
    bones = studio.pose.bones

    def deformation(bone):
        return (bone.matrix @ bone.bone.matrix_local.inverted()).to_quaternion().to_matrix()

    for name, prefix, frames in (("Run", "03 ", range(1, 17)), ("Wave", "01 ", range(41, 76))):
        studio.animation_data.action = next(a for a in actions if a.name.startswith(prefix))
        tracks = defaultdict(list)
        for tick, frame_number in enumerate(frames):
            bpy.context.scene.frame_set(frame_number)
            for side in "LR":
                joint = SIDE[side] if name == "Run" else side
                parent = deformation(bones["Chest"])
                path = "Body"
                for part, label in (("UpperArm", "Arm"), ("Forearm", "Forearm"), ("Hand", "Hand")):
                    bone = bones[part + "." + side]
                    rest = maps[bone.name][1].to_3x3().normalized()
                    world = deformation(bone) @ rest.transposed()
                    local = game @ parent.transposed() @ world @ game.transposed()
                    parent = world
                    if name == "Wave":  # wave with the game's right hand
                        local = mirror @ local @ mirror
                    q = local.to_quaternion()
                    path += "/" + label + joint
                    tracks[path].extend((tick/24, 1., q.x, q.y, q.z, q.w))
            for key in ("Laugh", "Blink.L", "Lift.L", "Lift.R"):
                tracks["Body/Head:" + key.replace(".", "")].extend((tick/24, 1., bones["Face"][key]))

        # Store native Godot Animation resources with the same joint paths as
        # the game. Keeping these independent also allows preview in the editor.
        seconds = (len(frames) if name == "Run" else len(frames)-1) / 24
        lines = ['[gd_resource type="Animation" format=3]', '', '[resource]',
                 f'resource_name = "{name}"', f'length = {seconds:.8g}',
                 f'loop_mode = {1 if name == "Run" else 2}']
        for idx, (path, values) in enumerate(tracks.items()):
            track = f'tracks/{idx}/'
            kind = "blend_shape" if ":" in path else "rotation_3d"
            keys = ", ".join(f'{v:.7g}' for v in values)
            lines.extend([track + f'type = "{kind}"', track + f'path = NodePath("{path}")',
                          track + 'interp = 1', track + f'keys = PackedFloat32Array({keys})'])
        (output / f"courier_{name.lower()}.tres").write_text("\n".join(lines)+"\n", encoding="utf-8", newline="\n")


def contact(node, points):
    """Convex supports for room clearance, contact IK and the geometry tests."""
    hull = bmesh.new()
    for point in points:
        hull.verts.new(point)
    bmesh.ops.convex_hull(hull, input=list(hull.verts))
    bmesh.ops.delete(hull, geom=[v for v in hull.verts if not v.link_faces], context='VERTS')
    mesh = bpy.data.meshes.new(node.name + " contact")
    hull.to_mesh(mesh)
    hull.free()
    node.data = mesh
    assert mesh.polygons, node.name


def evaluated(source, section):
    # Keep the authored loops at the cuffs, socks, folded envelope and palms.
    # The head and cap are the only high-resolution sculpts.
    if section not in (1, 3) or (section == 3 and not source.modifiers):
        return source.data
    if section == 1:
        # Blender's collapse modifier interpolates custom point attributes.
        # Carry the *deltas* through a single reduction of the neutral mesh,
        # so all expressions keep identical vertex order and UV seams.
        mesh = source.data
        assert all(len(p.vertices) == 4 for p in mesh.polygons), source.name
        ear_slot = mesh.materials.find("Apricot / ear folds")
        ears = sorted({i for p in mesh.polygons if p.material_index == ear_slot for i in p.vertices})
        head = source.vertex_groups["Head"]
        assert ears and all(head.weight(i) == 1. for i in ears), "Ears must follow the skull"
        rest = np.empty(len(mesh.vertices) * 3, np.float32)
        mesh.vertices.foreach_get("co", rest)
        for key in mesh.shape_keys.key_blocks[1:]:
            pose = np.empty_like(rest)
            key.data.foreach_get("co", pose)
            attr = mesh.attributes.new("Delta" + key.name, 'FLOAT_VECTOR', 'POINT')
            delta = pose - rest
            assert not delta.reshape(-1, 3)[ears].any(), ("Ear moved", key.name)
            attr.data.foreach_set("vector", delta)
    for mod in source.modifiers:
        if mod.type == 'SUBSURF' or section == 1:
            mod.show_viewport = False
    decimate = source.modifiers.new("Game silhouette", 'DECIMATE')
    # The retopologized head has fewer quads. Keep the original triangle budget.
    decimate.ratio = .50 if section == 1 else .225
    decimate.use_collapse_triangulate = True
    if section == 1:
        # Preserve the ears, irises, lip loops and moving eyelid margins.
        # Collapsing the lid into the sclera folds it during a full blink.
        reduce = source.vertex_groups.new(name="Safe to collapse")
        fixed = set(ears) | {i for p in mesh.polygons if p.material_index in (3, 4, 5, 6, 7) for i in p.vertices}
        for side in ('L', 'R'):
            blink = mesh.attributes["DeltaBlink." + side]
            fixed.update(i for i, v in enumerate(blink.data) if v.vector.length_squared > 1.e-8)
        reduce.add([v.index for v in mesh.vertices if v.index not in fixed], 1., 'REPLACE')
        decimate.vertex_group = reduce.name
        decimate.vertex_group_factor = 1.
    deps = bpy.context.evaluated_depsgraph_get()
    return source.evaluated_get(deps).data


def check_cage(mesh):
    cage = bmesh.new()
    try:
        cage.from_mesh(mesh)
        assert all(e.is_manifold and e.is_contiguous for e in cage.edges), mesh.name
        assert all(v.is_manifold for v in cage.verts), mesh.name
        assert all(f.calc_area() > 1e-10 for f in cage.faces), mesh.name
    finally:
        cage.free()


def check_expressions(mesh, deltas):
    """A closed mesh can still fold through itself after reduction or a blink."""
    check_cage(mesh)
    mesh.calc_loop_triangles()
    triangles = [tuple(t.vertices) for t in mesh.loop_triangles]
    rest = np.empty(len(mesh.vertices) * 3, np.float32)
    mesh.vertices.foreach_get("co", rest)
    shift = np.zeros_like(rest)
    for name in (None, *FACE):
        if name:
            deltas[name].data.foreach_get("vector", shift)
        points = (rest + shift).reshape(-1, 3)
        tree = BVHTree.FromPolygons(points, triangles, all_triangles=True)
        for a, b in tree.overlap(tree):
            if a < b:
                assert set(triangles[a]).intersection(triangles[b]), ("Face overlap", name, a, b)


def fit(output, runtime, wardrobe):
    source = Path(__file__).resolve().parents[2] / "assets/people/Courier.blend"
    with bpy.data.libraries.load(str(source)) as (library, imported):
        imported.collections = [name for name in library.collections if name.startswith("COURIER")]
        imported.actions = [name for name in library.actions if name.startswith(("01 ", "02 ", "03 "))]
    cast = imported.collections[0]
    bpy.context.scene.collection.children.link(cast)
    studio = next(o for o in cast.all_objects if o.type == "ARMATURE")
    joints = {b.name: b.head_local.copy() for b in runtime.data.bones}
    maps = bindings(studio, joints)
    movement(studio, imported.actions, maps, output)
    studio.animation_data.action = next(a for a in imported.actions if a.name.startswith("01 "))
    studio.data.pose_position = "REST"
    bpy.context.scene.frame_set(1)
    wardrobe.hide_viewport = False
    wardrobe.hide_render = False
    bpy.context.view_layer.update()
    controls = {o.name: o for o in wardrobe.objects}
    rigid = {name: Batch() for name in ("Locks", "LocksFree", "HatPost", "FootL", "FootR")}
    rigid["Head"] = Batch(FACE)
    body = Batch(GRIPS)
    contacts = defaultdict(list)
    finishes = {}
    for group in cast.children:
        if not group.name[:2].isdigit():
            continue
        section = int(group.name[:2])
        if section == 0:
            continue
        for obj in group.all_objects:
            if obj.type != 'MESH':
                continue
            if section in (1, 2, 4, 5, 6, 7):
                check_cage(obj.data)
            if section in (1, 4, 5, 7):
                # Reject missing influences before the fitter normalizes weights.
                for v in obj.data.vertices:
                    assert abs(sum(g.weight for g in v.groups) - 1.) < 1.e-5, (obj.name, v.index)
                    assert all(obj.vertex_groups[g.group].name in maps for g in v.groups), obj.name
            world = obj.matrix_world.copy()
            mesh = evaluated(obj, section)
            source_keys = mesh.shape_keys.key_blocks if section == 8 else []
            grip = mesh.shape_keys.key_blocks["Grip"] if section == 5 else None
            deltas = {key: mesh.attributes["Delta" + key] for key in FACE} if section == 1 else {}
            colors = mesh.color_attributes.get('Original complexion')
            uv = mesh.uv_layers.active
            names = {g.index: g.name for g in obj.vertex_groups if g.name in maps}
            if section == 1:
                check_expressions(mesh, deltas)
                # The painted head and neck share one continuous surface. Both
                # batches must bind every vertex at their seam to the head.
                cranial = {i for f in mesh.polygons if f.center.z > 3.49 for i in f.vertices}
            local = {}
            for face in mesh.polygons:
                mat = mesh.materials[face.material_index]
                if mat not in finishes:
                    finishes[mat] = finish(mat, output)
                color, surface = finishes[mat]
                if section == 8 or (section == 1 and face.center.z > 3.49):
                    part = "Head"
                elif section == 2:
                    part = "LocksFree" if obj.users_collection[0].name.startswith("Top ") else "Locks"
                elif section == 3:
                    part = "HatPost"
                elif section == 6:
                    part = "Foot" + SIDE[obj.parent_bone[-1]]
                else:
                    part = "Body"
                batch = rigid.get(part, body)
                polygon = []
                # The two open mouth inserts use an inward-facing control
                # cage in Blender with Solidify. Keep just its front surface.
                corners = list(face.loop_indices)
                if section == 8 and obj.name.startswith("Smile"):
                    corners.reverse()
                for corner in corners:
                    vi = mesh.loops[corner].vertex_index
                    v = mesh.vertices[vi]
                    if (part, vi) not in local:
                        p = world @ v.co
                        offsets = {}
                        weights = defaultdict(float)
                        if part != "Body":
                            bind = maps["Foot." + SIDE[part[-1]] if part.startswith("Foot") else "Head"][1]
                            point = bind @ p
                            for name, attr in deltas.items():
                                delta = attr.data[vi].vector
                                if delta.length_squared > 1.e-14:
                                    offsets[name] = bind.to_3x3() @ delta
                            for key in source_keys:
                                if key.name in FACE:
                                    delta = key.data[vi].co - v.co
                                    if delta.length_squared > 1.e-14:
                                        offsets[key.name] = bind.to_3x3() @ world.to_3x3() @ delta
                        else:
                            influences = {names[g.group]: g.weight for g in v.groups
                                          if g.group in names and g.weight > .0001}
                            if obj.parent_bone:
                                influences = {obj.parent_bone: 1.}
                            if section == 1:
                                # Blend from the collar to the jaw. During GoThere
                                # the torso stretches sideways under a level face.
                                t = 1. if vi in cranial else min(1., max(0., (p.z - 3.23) / .23))
                                t = t * t * (3. - 2. * t)
                                influences = {"Chest": 1. - t, "Head": t}
                            assert influences, (obj.name, vi)
                            total = sum(influences.values())
                            point = Vector()
                            if grip:
                                squeeze = world.to_3x3() @ (grip.data[vi].co - v.co)
                            for bone, raw in influences.items():
                                target, bind = maps[bone]
                                w = raw / total
                                point += (bind @ p) * w
                                weights[target] += w
                                if grip and squeeze.length_squared > 1.e-14:
                                    name = "Grip" + SIDE[bone[-1]]
                                    offsets[name] = offsets.get(name, Vector()) + bind.to_3x3() @ squeeze * w
                            lead = max(weights, key=weights.get)
                            if lead not in ("Head", "FootL", "FootR"):
                                contacts[lead].append(point - joints[lead])
                        local[part, vi] = batch.vertex(point, weights, offsets)
                    polygon.append(local[part, vi])
                    batch.uv.append(tuple(uv.data[corner].uv) if uv else (0., 0.))
                    batch.colors.append(color or tuple(colors.data[vi].color))
                    batch.finish.append(surface)
                batch.faces.append(polygon)

    for name, group in rigid.items():
        node = controls[name]
        if name.startswith("Foot"):
            sole = min(v.z for v in group.points)
            for point in group.points:
                point.z -= sole
        group.build(node, node.matrix_world.translation)
    for name, points in contacts.items():
        contact(controls[name], points)
    assert set(contacts) == {"Body", "ArmL", "ArmR", "ForearmL", "ForearmR",
                             "ThighL", "ThighR", "CalfL", "CalfR", "HandL", "HandR"}
    # The existing phone, daisy and optional hats are accessories. All other
    # geometry in the game, including the cap, comes from the studio source.
    # Seat these on the smaller crown, leaving room for the moving fringe.
    controls["HatBow"].location.z -= .138
    controls["HatBow"].scale.xy = (.79, .84)
    controls["Daisy"].location.xy = (-.257, -.224)
    controls["HatSprout"].location.z -= .074
    controls["HatStraw"].location.z -= .051
    parts = [controls[n] for n in [*rigid, *contacts, "Root", "Phone", "HatBow", "HatStraw", "HatSprout", "Daisy"]]
    skin = bpy.data.objects["Courier"]
    skin.vertex_groups.clear()
    body.build(skin, Vector())
    for v in skin.data.vertices:
        assert 1 <= len(v.groups) <= 4, v.index
        assert abs(sum(g.weight for g in v.groups) - 1.) < 1.e-5, v.index
        assert all(skin.vertex_groups[g.group].name in runtime.data.bones for g in v.groups)
    shapes = skin.data.shape_keys.key_blocks
    for name in GRIPS:
        moved = [i for i, (a, b) in enumerate(zip(shapes[name].data, shapes[0].data))
                 if (a.co - b.co).length > .0001]
        assert moved and any((shapes[name].data[i].co - shapes[0].data[i].co).length > .01
                             for i in moved), name
        hand = skin.vertex_groups["Hand" + name[-1]].index
        assert all(any(g.group == hand for g in skin.data.vertices[i].groups) for i in moved), name
    bpy.context.scene.collection.children.unlink(cast)
    bpy.context.view_layer.update()
    return parts

"""Validate Kitt's Blender performance and export the two island GLBs."""

from collections import defaultdict
from pathlib import Path
import sys

import bmesh
import bpy
import numpy as np


OUTPUT = Path(__file__).resolve().parents[2] / "game/world/people"
SCENE = bpy.context.scene
RIG = bpy.data.objects["Kitt"]
SKIN = bpy.data.objects["Courier"]
SOCKETS = bpy.data.objects["Root"].users_collection[0]
PAWS = ("GripL", "GripR", "FanL", "FanR")
BODY = PAWS + ("FoldL", "StrideL", "FoldR", "StrideR", "Seat", "Bound")
FACE = ("BlinkL", "BlinkR", "LiftL", "LiftR", "AimXPos", "AimXNeg",
        "AimZPos", "AimZNeg", "Laugh", "Ooh", "Focus", "Worry", "BlinkArc", "Cheer")


def positions(mesh):
    xyz = np.empty((len(mesh.vertices), 3), np.float32)
    mesh.vertices.foreach_get("co", xyz.ravel())
    return xyz


def validate():
    """Check the editable cage, then the actual deformation at each travel frame."""
    assert RIG.animation_data.action.name == "GoThere"
    assert (SCENE.frame_start, SCENE.frame_end, SCENE.render.fps) == (1, 73, 30)
    mesh = SKIN.data
    assert not mesh.validate(verbose=True)
    assert mesh.uv_layers.active.name == "UVMap"
    cage = bmesh.new()
    cage.from_mesh(mesh)
    try:
        assert all(e.is_manifold and e.is_contiguous for e in cage.edges)
        assert all(v.is_manifold for v in cage.verts)
        assert all(f.calc_area() > 1e-12 for f in cage.faces)
    finally:
        cage.free()
    for v in mesh.vertices:
        assert 1 <= len(v.groups) <= 4
        assert abs(sum(g.weight for g in v.groups) - 1.) < 1e-5
        assert all(SKIN.vertex_groups[g.group].name in RIG.data.bones for g in v.groups)
    shapes = mesh.shape_keys.key_blocks
    for name in BODY + FACE:
        key = shapes[name]
        assert key.value == 0., name
        moved = [v for v in mesh.vertices if (key.data[v.index].co - v.co).length > .0001]
        assert moved, name
        if name in PAWS:
            hand = SKIN.vertex_groups["Hand" + name[-1]].index
            assert all(any(g.group == hand for g in v.groups) for v in moved), name
    for i in range(2, 17):
        bone = RIG.data.bones[f"Tail{i:02}"]
        assert bone.use_connect and bone.parent.name == f"Tail{i-1:02}"

    depsgraph = bpy.context.evaluated_depsgraph_get()
    feet = {SKIN.vertex_groups["Foot" + side].index for side in "LR"}
    foot_indices = [v.index for v in SKIN.evaluated_get(depsgraph).data.vertices
                    if any(g.group in feet and g.weight > .99 for g in v.groups)]
    assert foot_indices
    for frame in range(1, 74):
        SCENE.frame_set(frame)
        xyz = positions(SKIN.evaluated_get(depsgraph).data)
        assert np.isfinite(xyz).all() and np.abs(xyz).max() < 4, frame
        bottom = xyz[foot_indices, 2].min()
        assert bottom > -.003, (frame, bottom)
        if frame in (1, 5, 57, 58, 59, 73):
            assert bottom < .006, (frame, bottom)
        bones = RIG.pose.bones
        head = bones["Head"].matrix.to_scale()
        assert max(head) - min(head) < .001, frame
        if frame == 21:
            assert bones["Body"].matrix.to_scale().z > 2.4
            assert bones["HandR"].matrix.translation.x < -1.5
            assert bones["FootL"].matrix.translation.x > 1.5
            assert bones["Worry"].scale.z > .99
    SCENE.frame_set(1)
    print(f"Checked 73 frames, {len(mesh.vertices)} control vertices and {len(BODY + FACE)} shapes.")


def seated_hull():
    """Measure the compressed coat in pelvis space. The standing tufts hang below it."""
    original = RIG.animation_data.action
    RIG.animation_data.action = bpy.data.actions["Sit"]
    SCENE.frame_set(1)
    try:
        assert SKIN.data.shape_keys.key_blocks["Seat"].value == 1.
        hips = RIG.pose.bones["Body"]
        local = hips.bone.matrix_local @ hips.matrix.inverted()
        mesh = SKIN.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
        return [local @ v.co for v in mesh.vertices]
    finally:
        RIG.animation_data.action = original
        SCENE.frame_set(1)


def evaluate():
    """Sample the same subdivision stencil for the skin and each shape."""
    armature = next(m for m in SKIN.modifiers if m.type == "ARMATURE")
    # Disconnect the pose drivers in this temporary export scene so that
    # each sampled delta contains exactly one control at full strength.
    SKIN.data.shape_keys.animation_data_clear()
    armature.show_viewport = False
    depsgraph = bpy.context.evaluated_depsgraph_get()

    def evaluated():
        bpy.context.view_layer.update()
        return SKIN.evaluated_get(depsgraph)

    mesh = bpy.data.meshes.new_from_object(evaluated(), preserve_all_data_layers=True, depsgraph=depsgraph)
    shapes = {}
    for name in BODY + FACE:
        key = SKIN.data.shape_keys.key_blocks[name]
        key.value = 1.
        shapes[name] = positions(evaluated().data)
        key.value = 0.
    armature.show_viewport = True
    return mesh, shapes


def weights(mesh):
    """Smooth subdivision can introduce fifth influences at the shoulder and hip."""
    result = []
    for v in mesh.vertices:
        ordered = sorted(v.groups, key=lambda g: -g.weight)[:4]
        total = sum(g.weight for g in ordered)
        assert total > 0
        result.append([(SKIN.vertex_groups[g.group].name, g.weight / total) for g in ordered if g.weight])
    return result


def finish(material):
    # UV2.x distinguishes coat, eye, and solid colours. UV2.y stores roughness.
    shader = next(n for n in material.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    base = shader.inputs["Base Color"]
    if base.is_linked:
        image = base.links[0].from_node.image
        assert image.packed_file
        if material.name.endswith("/ Coat"):
            (OUTPUT / "kitt.png").write_bytes(image.packed_file.data)
        color = (1., 1., 1., 1.)
        surface = .5 if material.name.endswith("/ Eye") else 0.
    else:
        color = tuple(base.default_value)
        surface = 1.
    return color, (surface, shader.inputs["Roughness"].default_value)


def skin(name, source, polygons, joints, shapes, names, materials):
    """One draw per region. Keep normals and weights identical across the neck."""
    mesh = bpy.data.meshes.new(name)
    obj = bpy.data.objects.new(name, mesh)
    SCENE.collection.objects.link(obj)
    obj.parent = RIG
    obj.modifiers.new("Kitt", "ARMATURE").object = RIG
    remap = {}
    faces, uv, colors, surfaces = [], [], [], []
    texture = source.uv_layers.active.data
    for polygon in polygons:
        faces.append([remap.setdefault(i, len(remap)) for i in polygon.vertices])
        color, surface = materials[polygon.material_index]
        for corner in polygon.loop_indices:
            uv.append(tuple(texture[corner].uv))
            colors.append(color)
            surfaces.append(surface)
    indices = list(remap)
    mesh.from_pydata(positions(source)[indices].tolist(), [], faces)
    mesh.update()
    assert not mesh.validate(), name
    mesh.polygons.foreach_set("use_smooth", [True] * len(faces))
    mesh.normals_split_custom_set_from_vertices([source.vertices[i].normal for i in indices])
    for label, pairs in (("UVMap", uv), ("Finish", surfaces)):
        layer = mesh.uv_layers.new(name=label)
        layer.data.foreach_set("uv", np.asarray(pairs, np.float32).ravel())
    albedo = mesh.color_attributes.new(name="Albedo", type="FLOAT_COLOR", domain="CORNER")
    albedo.data.foreach_set("color", np.asarray(colors, np.float32).ravel())
    groups = {}
    for i, j in remap.items():
        for joint, weight in joints[i]:
            if joint not in groups:
                groups[joint] = obj.vertex_groups.new(name=joint)
            groups[joint].add([j], weight, 'REPLACE')
    obj.shape_key_add(name="Basis")
    for key in names:
        shape = obj.shape_key_add(name=key, from_mix=False)
        shape.data.foreach_set("co", shapes[key][indices].ravel())
        shape.value = 0.
    print(name, len(mesh.vertices), "vertices,", len(mesh.loop_triangles), "triangles")
    return obj


def contact(node, points):
    """Convex supports for terrain, reach and room clearance. Never rendered."""
    hull = bmesh.new()
    for point in points:
        hull.verts.new(point - node.matrix_world.translation)
    bmesh.ops.convex_hull(hull, input=list(hull.verts))
    bmesh.ops.delete(hull, geom=[v for v in hull.verts if not v.link_faces], context='VERTS')
    mesh = bpy.data.meshes.new(node.name + " contact")
    hull.to_mesh(mesh)
    hull.free()
    assert mesh.polygons, node.name
    proxy = bpy.data.objects.new("Contact", mesh)
    SOCKETS.objects.link(proxy)
    proxy.parent = node.parent
    proxy.matrix_basis = node.matrix_basis
    for child in list(node.children):
        child.parent = proxy
    name = node.name
    bpy.data.objects.remove(node, do_unlink=True)
    proxy.name = name


def fit():
    SOCKETS.hide_viewport = False
    SOCKETS.hide_render = False
    bpy.context.view_layer.update()
    seated = seated_hull()
    mesh, shapes = evaluate()
    assert len(mesh.vertices) == len(seated)
    joints = weights(mesh)
    materials = [finish(m) for m in mesh.materials]
    contacts = defaultdict(list)
    for v, row in zip(mesh.vertices, joints):
        joint = row[0][0]
        if joint.startswith("Ear"):
            joint = "Head"
        if joint in ("Chest", "Neck", "Ruff", "Bib", "Belly", "Fringe"):
            joint = "Body"
        if joint == "Body" and v.co.z < RIG.data.bones["Body"].head_local.z:
            contacts[joint].append(seated[v.index])
        elif not joint.startswith("Tail"):
            contacts[joint].append(v.co.copy())
    for name, points in contacts.items():
        contact(SOCKETS.objects[name], points)
    assert all(o.type == "MESH" or o.name in ("Root", "VisorFit") for o in SOCKETS.objects)
    head = {i for i, row in enumerate(joints) if row[0][0] in ("Head", "EarL", "EarR")}
    face, body = [], []
    for poly in mesh.polygons:
        region = face if all(i in head for i in poly.vertices) else body
        region.append(poly)
    SKIN.name = "Edit cage"
    suit = skin("Courier", mesh, body, joints, shapes, BODY, materials)
    portrait = skin("Face", mesh, face, joints, shapes, FACE, materials)
    return suit, portrait


def export(name, objects, animated):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.hide_set(False)
        obj.hide_render = False
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    # Baking global joint transforms avoids shear when the body stretches
    # independently of the head. Leave the source hierarchy fully editable.
    result = bpy.ops.export_scene.gltf(
        filepath=str(OUTPUT / (name + ".glb")),
        export_format="GLB",
        export_yup=True,
        use_selection=True,
        export_materials="NONE",
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
        export_try_sparse_sk=True,
        export_animations=animated,
        export_animation_mode="ACTIVE_ACTIONS",
        export_nla_strips_merged_animation_name="GoThere",
        export_hierarchy_flatten_bones=animated,
        export_force_sampling=True,
        export_frame_range=True,
        export_anim_slide_to_zero=True,
        export_skins=animated,
    )
    assert result == {"FINISHED"}


if __name__ == "__main__":
    validate()
    if "--" in sys.argv and "export" in sys.argv[sys.argv.index("--") + 1:]:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import courier
        suit, portrait = fit()
        courier.export_actions(OUTPUT, RIG, suit)
        export("kitt_portal", [RIG, suit, portrait], True)
        export("player", list(SOCKETS.objects), False)

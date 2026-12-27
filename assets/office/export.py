"""Export the Office mesh libraries from Blender or compare them with the game assets."""

import argparse
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

import bmesh
import bpy
from mathutils import Vector


HERE = Path(__file__).resolve().parent
MESHES = HERE.parents[1] / "game/plugins/host/location/waterfront/meshes"
LIBRARIES = ("Building", "Curtains", "Furnishings", "Waterfront")


def visible_from_office(source):
    """Keep any polygon that can face a window on either floor."""
    mesh = source.copy()
    mesh.calc_loop_triangles()
    # Blender is Z-up. The second floor sees the same district 3.6 m lower.
    center = Vector((0, 0, 3))
    radius = Vector((16.5, 12.5, 4))
    keep = set()
    for triangle in mesh.loop_triangles:
        normal = triangle.normal
        distance = normal.dot(center - mesh.vertices[triangle.vertices[0]].co)
        extent = Vector(tuple(abs(v) for v in normal)).dot(radius)
        if distance + extent >= -0.01:
            keep.add(triangle.polygon_index)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    return mesh


def pack_gather(obj):
    """Keep cloth UVs fixed and store the fully gathered pose for the vertex shader."""
    mesh = obj.data
    if not mesh.shape_keys or "Gather" not in mesh.shape_keys.key_blocks:
        raise ValueError(f"{obj.name} needs a Gather shape key")
    obj.active_shape_key_index = 0
    key = mesh.shape_keys.key_blocks["Gather"]
    key.value = 0
    target = mesh.uv_layers.new(name="Gather")
    colors = mesh.color_attributes.active_color.data
    for i, loop in enumerate(mesh.loops):
        point = key.data[loop.vertex_index].co
        lift = point.z - mesh.vertices[loop.vertex_index].co.z
        if not 0 <= lift <= 0.1:
            raise ValueError(f"{obj.name} must lift by 0 to 10 cm at vertex {loop.vertex_index}")
        # glTF flips V and uses -Y for depth. The blue lane carries vertical travel.
        target.data[i].uv = (point.x, 1.0 + point.y)
        colors[i].color[2] = lift * 10
    mesh.uv_layers.active_index = 0
    mesh.uv_layers[0].active_render = True
    obj.shape_key_clear()


def export(library, path):
    bpy.ops.wm.open_mainfile(filepath=str(HERE / f"{library}.blend"), load_ui=False, use_scripts=False)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        if obj.parent or not obj.matrix_world.to_3x3().is_identity or obj.modifiers:
            raise ValueError(f"{obj.name} needs rotation, scale and modifiers applied and no parent")
        if not obj.visible_get():
            raise ValueError(f"Unhide {obj.name} before exporting")
        color = obj.data.color_attributes.active_color
        expected = {"Waterfront": "Facade", "Curtains": "Fold shade"}.get(library, "Underpaint")
        if len(obj.data.uv_layers) != 1:
            raise ValueError(f"{obj.name} needs one UV layer")
        if (not color or color.name != expected or color.domain != "CORNER"
                or color.data_type != "FLOAT_COLOR"):
            raise ValueError(f"{obj.name} needs {expected} as the active float colour on face corners")

        # The Blender layout arranges parts for inspection. The game supplies
        # the world placement and the pose of each moving assembly.
        obj.select_set(True)
        obj.location = (0, 0, 0)
        if library == "Waterfront":
            obj.data = visible_from_office(obj.data)
        elif library == "Curtains":
            pack_gather(obj)
    bpy.context.view_layer.update()

    # Godot supplies a single shader material for each part at runtime.
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", use_selection=True, check_existing=False,
        export_materials="NONE", export_vertex_color="ACTIVE",
        export_all_vertex_colors=False, export_active_vertex_color_when_no_material=True,
        export_attributes=False, export_extras=False, export_yup=True,
        export_texcoords=True, export_normals=True, export_tangents=False,
        export_animations=False, export_skins=False, export_morph=False,
        export_cameras=False, export_lights=False,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Compare bytes without updating the game")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    stale = []
    with TemporaryDirectory() as temp:
        for library in LIBRARIES:
            destination = MESHES / f"{library.lower()}.glb"
            scratch = Path(temp) / destination.name
            export(library, scratch)
            data = scratch.read_bytes()
            if destination.exists() and destination.read_bytes() == data:
                continue
            if args.check:
                stale.append(destination.name)
            else:
                destination.parent.mkdir(parents=True, exist_ok=True)
                destination.write_bytes(data)
                print("Wrote", destination.name)
    if stale:
        raise ValueError(f"Missing or stale Office GLBs {stale}")
    print("Verified" if args.check else "Exported", len(LIBRARIES), "Office GLBs")


if __name__ == "__main__":
    main()

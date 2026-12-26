# Landside object masters

Each compressed `.blend` is the editable source for the matching [game GLB](../../game/features/objects/meshes/). Open the **About this object** text in Blender for model-specific notes. Named vertex groups select details for editing.

## Edit

Work in metres with the base at Z = 0 and the front facing −Y. Godot imports these as Y up and +Z forward. Keep the `Craft` mesh, separate named parts, pivots and split normals. Preserve the openings in [Kit](../../game/features/objects/kit.gd) for displays added at runtime.

| Channel | Purpose |
| --- | --- |
| `Finish` UV | Give all three corners of a triangle the same dye and finish IDs. Use Blender U = dye + 0.25 and V = 0.75 − finish. Both IDs export with 0.25 added. |
| `Dye` | Linear underpaint and contact shading, exported as `COLOR_0`. Dye slot 0 preserves fixed colours. |
| `Studio`, `Harbour`, `Surface` | Solid viewport colour, preview palette and surface properties. These stay in Blender. |

Use the column order in [Kit.DYES](../../game/features/objects/kit.gd) and the finish IDs in [glaze.gdshader](../../game/features/objects/glaze.gdshader). Keyboard dyes 15–17 pair with legend inks 18–20. The exporter assigns `Glaze` in memory and writes one surface per mesh.

## Export

From the repository root, use Blender 5.2.3 LTS and its bundled glTF exporter for byte comparisons.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/objects/export.py -- desk keyboard
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/objects/export.py -- --check
```

Omit the object IDs to export the library. `--check` exports to a temporary directory and fails on differing bytes or missing files. Run the [Godot checks](../../scripts/objects/README.md) after editing.

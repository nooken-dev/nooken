# Puffin Bay object library

The checked-in GLBs are ready for normal Godot import. Regenerate all models with Blender 5.2 from the repository root in PowerShell.

~~~powershell
& 'C:\Program Files\Blender Foundation\Blender 5.2\blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python scripts/objects/bake.py --
~~~

Pass individual model IDs after the final double dash to rebuild a subset. For example, append `desk keyboard`. Model scripts are deterministic and use only the Blender Python environment. The first material coordinate selects a dye slot. The second selects the material finish. Vertex colours contain the underpaint and soft contact shading.

Run the isolated Godot checks with `node scripts/objects/verify.mjs`. Pass the Godot console executable as an optional argument or set the `GODOT` environment variable. The script copies the runtime library to `target/objects` and checks the real imported models against `platform/bridge/catalog.json`. It tests placement extents, named animation parts, display UVs, six styles, the printer travel envelope, sliding-door clearance, all 216 combinations of keycap colours, and sixteen roof combinations. Add `--render` to project two changing textures through the live media shader, render off screen and check all four corners of every display.

## Runtime

`Kit.make(kind, style)` returns a grounded Node3D facing local +Z. `Kit.set_style(instance, style)` changes the finish in place. Media surfaces use a direct `Screen` child. Assign `material_override` on that node to display media and clear the override to restore its idle illustration. The mesh is shared by all instances of the same kind.

`Kit.keycaps(instance, letter_style, modifier_style, accent_style)` changes one keyboard without touching its case. Call it after `set_style` to mix colours. Each group accepts a style number from 0 to 5 and carries its matching legend ink. `Kit.keycap_color(group, style)` returns the corresponding sRGB swatch. Letters use group 0, modifiers use 1 and accents use 2.

`Kit.set_open(instance, amount)` takes a value from zero to one and stacks the six leaves of a door or garden gate inside the jambs. The case uses its own hinged `Lid` child, rotating from zero to approximately -1.78 radians on local X. The record and fan have `Record` and `Rotor` meshes respectively, each rotating around local Z.

`Kit.set_roof_edges(instance, mask)` accepts a bit mask for exposed local edges. +Z uses 1, +X uses 2, -Z uses 4 and -X uses 8. Six base meshes and quarter-turn rotations cover every combination.

The printer build surface is 0.0065 m above the `Bed` pivot. Send `Carriage` along X from -0.25 to 0.25 m and Z from -0.094 to 0.275 m. The nozzle is at Y 0.668 m. Move the `Rails` on Z with the carriage and the bed on Y from 0.655 to 0.229 m. Individual docked heads are `Dock0` to `Dock3`.

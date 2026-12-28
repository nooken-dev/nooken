# Nooken object library

The checked-in GLBs are ready for normal Godot import. Edit the [Blender object masters](../../assets/objects/README.md) and use their exporter to update the corresponding game meshes. The [printer master](../../assets/studio/printer.blend) is separate.

The procedural bakers in this directory are legacy references. Running `bake.py` overwrites the artist-edited GLBs with earlier geometry.

## Verification

Compare the saved masters to the game library from the repository root. This check leaves the game files unchanged.

~~~powershell
& 'C:\Program Files\Blender Foundation\Blender 5.2\blender.exe' -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/objects/export.py -- --check
~~~

Run the isolated Godot checks with `node scripts/objects/verify.mjs`. Pass the Godot console executable as an optional argument or set the `GODOT` environment variable. The script copies the runtime library to `target/objects` and checks the real imported models against `platform/bridge/catalog.json`. It tests placement extents, named animation parts, display UVs, six styles, the printer travel envelope, sliding-door clearance, all 216 combinations of keycap colours, and sixteen roof combinations. Add `--render` to project two changing textures through the live media shader, render off screen and check all four corners of every display.

## Runtime

`Kit.make(kind, style)` returns a grounded Node3D facing local +Z. `Kit.set_style(instance, style)` changes the finish in place. Media surfaces use a direct `Screen` child. Assign `material_override` on that node to display media and clear the override to restore its idle illustration. The mesh is shared by all instances of the same kind.

`Kit.keycaps(instance, letter_style, modifier_style, accent_style)` changes one keyboard without touching its case. Call it after `set_style` to mix colours. Each group accepts a style number from 0 to 5 and carries its matching legend ink. `Kit.keycap_color(group, style)` returns the corresponding sRGB swatch. Letters use group 0, modifiers use 1 and accents use 2.

`Kit.set_open(instance, amount)` takes a value from zero to one and stacks the six leaves of a door or garden gate inside the jambs. The [game](../../game/world/stage.gd) opens the case by rotating its `Lid` from zero to −1.41 radians around local X. The [verifier](verify.gd) exercises the hinge at −1.78 radians. The record and fan have `Record` and `Rotor` meshes respectively, with pivots on local Z.

`Kit.set_roof_edges(instance, mask)` accepts a bit mask for exposed local edges. +Z uses 1, +X uses 2, -Z uses 4 and -X uses 8. Six base meshes and quarter-turn rotations cover every combination.

The [Snapmaker instrument](https://github.com/nooken-dev/nooken-plugins/blob/main/snapmaker/godot/instrument.gd) maps the printer's 270 mm build volume to local travel. The build surface sits about 0.0065 m above the `Bed` pivot. `Rails` follows `Carriage` on Z while `Bed` moves on Y. Individual docked heads are `Dock0` to `Dock3`.

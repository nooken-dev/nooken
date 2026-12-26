# Props and fittings

Open the model's Blender 5.2 scene and edit in metres. These are the working meshes for the archive cabinet, research board, cinema frame, keypad, printer, six meeting items, eight workshop items, console, fallback parcel, room plinth, compass enamel, pushpin and mist. The other desk objects are in [the object library](../objects/README.md).

Keep +Z up and −Y forward in Blender. Apply rotation and scale to the mesh. Leave each moving part unparented and keep its origin on its hinge, axle or rail. The exporter writes object translations in Godot's Y-up coordinates. The scene property `Runtime model` names the destination. An object's `GLTF part` value sets its export order.

## Editing the surface

| Data | Purpose |
| --- | --- |
| `Panel` | Face selection for parts such as the cabinet hardware, printer carriage and paper folds. |
| `Interior` | Faces hidden inside the same assembly. Clear the flag on any faces a design change exposes. The master retains these for future edits. |
| `Underpaint` | Linear corner colour. The exporter converts it to the normalised 8-bit `COLOR_0` stream. |
| `Harbour preview` | Local look development for the default colours. Check all six finishes in Godot. |
| `Finish and movement` | Corner UVs. Preserve the integer dye and finish cells and any fractional movement or texture coordinates. |

[Glaze](../../game/features/objects/glaze.gdshader) reads the exported UVs after the V flip. An ordinary palette face uses Blender U = dye + 0.25 and V = 0.75 − finish. The board's cork uses the fractional coordinates in finish 21, and the printer uses fractional coordinates for the flexing cable and spools. Packing these cells into a conventional image atlas changes the animation and colours.

## Fit and inspection

- Check the board, printer, cinema, workshop and meeting screens with real content. Keep the apertures clear of the live surfaces and their cutaway states.
- Preserve the mating surfaces between [the compass](../objects/link.blend) and [its enamel](enamel.blend). Check the poles and brass meridian after either changes.
- Check the [pin cap diameter and spacing](../../game/features/board/kit.gd) together. Pin positions follow the same project coordinates as the visible cards.
- Keep the room plinth level at the top and the parcel grounded. Godot scales both to their actual footprint.

## Export

Run from the repository root. Omit the stems to process the entire collection. The check compares bytes without writing any game files.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P scripts/art/export_props.py -- mail sorter
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P scripts/art/export_props.py -- --check
node tests/assets/test-glb.mjs
node scripts/workshop/verify.mjs --render
node scripts/objects/verify.mjs --render
```

Reimport the affected scenes in Godot and [refresh the inventory art](../README.md#refresh-the-catalog).

# Crew props and pendant

Open the scene in Blender 5.2.3 LTS. Each file has a **READ ME** text block and vertex groups for selecting details. Edit the meshes in Edit Mode. Keep object names, origins and transforms intact. The crew scenes use object positions for display and the game attaches each mesh by its local origin.

| Source | Output | Keep intact |
| --- | --- | --- |
| `WorkerWardrobe.blend` | `game/world/people/agent_wardrobe.glb` | The scarf follows Body. The other pieces follow Head. The second UV map, Palette, stores dye and shading. |
| `FieldKit.blend` | `game/world/people/field_kit.glb` | Check the sliding letter, screen hinge, cursor clearance and 53 mm button travel. |
| `AttentionProps.blend` | `game/world/people/attention_props.glb` | The canopy’s first UV map controls panels and burning. Edit its unwrap on the second map. Collection 07 previews linked parts and stays out of the export. The six strokes and two glints in `GlassTap` face local −Y with the origin at the knuckles. |
| `TailscalePendant.blend` | `plugins/tailscale/godot/pendant.glb` | Keep Network separate for the status light. Medallion’s second UV map, Finish, stores metallic and inverted roughness. |

Select each shell of **Wings** by its forewing or hindwing vertex group. The two right shoulders are marked in the object’s custom properties. Mirror across local X for the left. Keep the seam around each scalloped edge and the eight islands on **Unwrap**. The second UV map, **Iridescence**, has eight columns. The first four select membrane, rim, veins and pearl spots on the forewings. The last four do the same on the hindwings. Y sets the inverse tint weight.

Preserve the **Pigment** colour attribute and UV order. Save in Object Mode with the exported parts visible and selectable. The exporter reads the four saved scenes and leaves the Blender files unchanged.

Run from the repository root to update changed GLBs.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/people/export_wearables.py
```

To verify the saved scenes, run the byte comparison. It exits with an error for missing or different GLBs and leaves the game files untouched. Use the same Blender version for reproducible output.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/people/export_wearables.py -- --check
```

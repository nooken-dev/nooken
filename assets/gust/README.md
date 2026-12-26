# Travel gust

Open `gust.blend` in Blender 5.2.3. The two meshes sit side by side for editing.
The exporter removes their display offsets. Keep both names, local origins,
triangulation and point-domain `COLOR_0` paint. Apply rotations, scale and modifiers.

- **Throat** uses the `Helix` UV map for refraction and motion. U makes one turn
  from +X. Keep both sides of the cut welded, with the same V. In Blender the
  pearl is at V = 0, the lip at 1 and the outer skirt at 2.26. glTF flips V.
  Paint controls the color and strength of reflected light. Keep the outer
  edge dark so the wave fades cleanly into the island.
- **Leaf** is a single two-sided blade. Use the Midrib, Veins and Petiole
  groups for edits. The flight tints its paint for each of the 54 instances.

Run from the repository root. Omit `-- --check` to update `game/world/gust.glb`.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/gust/export.py -- --check
```

Keep mesh compression and generated LODs off in the Godot import. The vertex
shader needs the original phase values across the lip and UV cut.
`gust_import.gd` restores the transparent surface’s far-to-near draw order
after import. The wind ribbons and particles use their own shader-driven
strips in `gust_effects.gd`.

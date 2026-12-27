# Worn accessories

Edit the named mesh parts in **Blender 5.2 LTS**. The files display millimetres.
Blender +Z is up and −Y is forward. Apply modifiers before export and leave the
origin at the socket. The exporter reads every mesh in the scene, including hidden ones.

- `Visor.blend` sits on `Head`. Check the bridge above the nose and the band around
  the hair and ears from both sides. The glass glint follows the shield UVs.
- `Wristwatch.blend` sits on `ForearmL`. Kitt’s mount is fitted to the visible
  Mixamo forearm. Character ZIPs use their authored forearm socket. Keep the display facing Blender −X and the raised indices clear of the
  three gauges. Check the cuff in the wrist inspection pose and while running.

## Finish and UV controls

Preserve the material slot order on each part. The shader reads the zero-based
slot in `UV2.x` and the point attribute `Patina` in `UV2.y` as a color multiplier.

| File | 0 | 1 | 2 | 3 | 4 | 5 |
| --- | --- | --- | --- | --- | --- | --- |
| Visor | Lagoon glass | Gasket | Ivory ceramic | Knit | Warm brass | Status |
| Wristwatch | Lagoon strap | Woven piping | Porcelain | Brass | Tide seal | Monitor |

`Workshop` is the unstacked atlas for baking. Keep `Surface` as the runtime map.
Its watch face is centred at Blender UV (0, 1), which exports to (0, 0). Preserve
the cuff's repeating V and the headband's longitudinal U when moving seams. The
game supplies the strap color, meter readings and reflections.

## Export and verify

From the repository root, check the geometry and compare both GLBs byte for byte.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/accessories/export.py -- --check
```

Omit `--check` to update the two files under `game/plugins/bundled/` or use
`--out target/accessories-preview` for a trial export. Each asset becomes one
indexed surface. Keep the import sidecars alongside the GLBs.

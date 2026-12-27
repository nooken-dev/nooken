# Office mesh libraries

Edit the source files in Blender 5.2.3 LTS. Each file has an **About** text
block with dimensions and setup notes. Use the named vertex groups to select
parts of an assembly.

| Source | What to preserve |
| --- | --- |
| [Furnishings](Furnishings.blend) | Keep the 16 catalog items grounded at Z = 0. The desk and conference tops sit at 0.82 m and 0.79 m. Leave the divider glass, lift doors and indicators separate. |
| [Building](Building.blend) | Maintain panel widths, window openings, the 4 mm deck clearance and the left hinge of `Leaf`. Allow room for the live sign text. |
| [Curtains](Curtains.blend) | The 4, 6 and 12 m windows each use one left panel and a mirrored right panel. Keep the origin beneath the outer jamb and the flat 41 mm extension past the centre line. |
| [Waterfront](Waterfront.blend) | Edit the whole district. Export drops faces pointing away from both floors. Revisit the bounds in `visible_from_office` if the room dimensions change. |

Keep names, local origins and split normals intact. Work in metres with +Z up
and −Y facing the player. Apply rotation, scale and modifiers, unparent the
meshes and keep them visible. Object locations are for inspection in Blender.
The game places each part from its local origin.

## Surface data

Copy UVs and face corner colours from a matching face when adding detail.
Blender materials preview the result. The game reads the following attributes
after glTF flips the V coordinate.

* [Glaze](../../game/features/objects/glaze.gdshader) uses Blender UVs
  `(dye + 0.25, 0.75 - finish)` on the `Glaze` layer. The `Underpaint`
  float colours combine linear tint and contact shading.
* [Skyline](../../game/plugins/host/location/waterfront/skyline.gdshader) uses `Window grid`
  UVs `(family + 0.25, 0.75 - seed)`. In the `Facade` float colours, R and G
  hold normalized window coordinates. B and A hold the column and row counts
  divided by 255.

## Fitting the floor and glazing

In `Building`, keep `FloorFinish` at Z = 0 and extend it to the wall centre
lines at ±16.08 m and ±12.08 m. Removable tiles sit 8 mm above this face.
Keep `glass4`, `glass6` and `glass12` in their respective frames with local
Y = 0 and Z from 0.42 to 2.56 m. The window cutaway reads these bounds.
Both finishes use a single quad per sheet and shade by position in metres.

## Drawing the curtains

Edit the closed silhouette on `Basis` and the tied silhouette on `Gather`.
The `Runner tape` group fits under the sloped rail. At the opposite edge,
`Weighted hem` should overlap the sill in front view. The two centre facings
pass 8 mm apart in depth. Scrub the shape key to check the moving folds.

Keep `Tailoring` U in metres from the centre edge and V running from 0 at
the hem to 1 at the tape. The [braid and tie](../../game/plugins/host/location/waterfront/curtain.gdshader)
follow these UVs. Paint the two fold values in the red and green channels
of `Fold shade`, in the same order as the keys. The exporter stores the
gathered X and depth in a second UV set and the upward movement (0–10 cm)
in blue. Both panels use the same mesh and opaque cloth shader.

## Export

Save the sources and run these commands from the repository root. The first
updates missing or changed files in [the waterfront environment](../../game/plugins/host/location/waterfront/meshes/).
The second compares all four GLBs byte for byte without writing to the plugin.
Use the same Blender release for this comparison.

```sh
blender -b --factory-startup --disable-autoexec --threads 2 --python-exit-code 1 -P assets/office/export.py
blender -b --factory-startup --disable-autoexec --threads 2 --python-exit-code 1 -P assets/office/export.py -- --check
```

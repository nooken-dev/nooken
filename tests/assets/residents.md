# Resident face geometry

Run from the checkout root with Node.js 18 or newer. These checks read the
source GLBs directly and need no packages, Blender session or Godot import.

```sh
node --test tests/assets/test-resident-cases.mjs
node tests/assets/test-residents.mjs
```

The second command accepts an optional path to another checkout. It reports
the first failure per resident. Primitive and triangle indices start at zero.
Run the [general GLB checks](README.md) too for index validity, shells,
rest-pose normals and overlaps within each mesh.

The resident check locates the seven islanders' facial parts under Head and
checks for missing motion channels. It places eyes, lashes, brows, head and
mouth or beak in head space, then applies the general depth test to pairs
from different nodes in the exported bind pose.

## Expression range

[fabric.gdshader](../../game/world/people/fabric.gdshader) decodes travel from
normalized RGBA bytes and lip weights from UV2. The check uses the eyelid
closure and arch range, including the owl multiplier, and the jaw, lift and
pressure limits in [actor.gd](../../game/world/people/actor.gd). Keep these
formulas in sync with [residents.mjs](residents.mjs) when changing the rig.

For each moving triangle, the test bounds the dot product of its area vector
with each stored corner normal. The area vector is quadratic in each control
separately. Its Bernstein coefficients bound the whole interval, catching
folds between poses. The test subdivides uncertain intervals and excludes
unreachable jaw settings. For example, high lip pressure requires fright,
which also opens the jaw. A failed bound means the test could not establish
outward orientation with at least 0.00001 mm² projected area after 15 splits.
Inspect the reported triangle and its motion before editing the mesh.

## Limits

The reader expects the resident rigs' translation-only attachments, float
positions, normals and UV2, and normalized unsigned byte colors. It flags a
masked lip vertex crossing the centerline because that changes the shader's
absolute-value branch. The continuous check covers local triangle orientation.
It does not test moving parts against one another, general intersections,
GPU precision, lighting or Kitt's blend shapes. The bind-pose overlap test
shares the [visibility sampling limits](README.md#limits) of the GLB checks.

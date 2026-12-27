# GLB geometry checks

For the animated face channels, also run the [resident orientation and assembly checks](residents.md).

Run both checks from the repository root with Node.js 18 or newer. They read
source files directly and require no packages, Godot import or GPU.

```sh
node --test tests/assets/test-cases.mjs
node tests/assets/test-glb.mjs
```

The first command exercises small GLBs and checks source discovery. The
second scans `game/features`, `game/world` and `plugins`. It also includes
`game/ui` and `game/plugins/bundled` when present. It skips hidden directories,
`node_modules` and staged copies in `game/plugins/external`. Pass a different
repository root as its sole argument to check an older export. A failure
reports the first problem in each affected file.
Primitive and triangle numbers start at zero and follow the source index order.

## Hermes visitor

Run the Blender 5.2.3 check from the repository root to inspect closed topology, joint weights and face orientation over the [visitor timeline](../../assets/characters/README.md#edit-hermes). It also checks that a weight paint edit changes the exported GLB and that invalid weights are rejected. It leaves the master unchanged.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P tests/assets/check_hermes_rig.py
```

Use the [Godot suite](../README.md) with the built ZIP for foot placement, prop contact and interaction bounds.

## What fails

- A broken GLB 2.0 container, out-of-bounds buffer or accessor, inconsistent
  vertex counts, invalid triangle index, non-finite vertex data, stale bounds
  or a non-unit normal. The reader supports the collection's triangle meshes
  in one embedded buffer, including interleaved attributes and sparse targets.
- An unused vertex or an indexed edge with more than two incident faces or
  two faces wound the same way. Open borders and attribute seams are legal.
- A triangle smaller than 0.00001 mm², an edge no longer than 10 µm, or two
  same-facing triangles with the same three positions. These checks include
  hidden geometry. Separate UV corners can still occupy the same position.
- A stored corner normal whose dot product with the unit face normal is
  below −0.001. This allows tangents and small rounding errors. The comparison
  uses the original positions before morphs. A flat basis triangle has no
  reliable orientation and still has to open in the default pose.
- A closed shell with signed volume below −0.0001 mm³. The test joins positions
  rounded to the nearest micrometre across UV seams, then walks shared edges.
  A shell qualifies only when each edge occurs once in each direction. This
  catches a whole inverted part even when its shading normals match its winding.
- A potentially visible overlap of at least 0.1 mm² between same-facing
  triangles within 0.12 degrees of parallel. The test clips one triangle
  to the other's footprint and requires separation of at most 0.002 mm
  at every corner of the overlap. Shared edges and opposing faces pass.

For partial overlaps the test looks for a clear ray from the center or
inset corners of the overlap toward 12 directions around the horizon at
7, 31 and 52 degrees elevation. A covered join or downward-facing underside
can share a plane without failing. Other triangles in the same motion group
act as opaque blockers from either side.

The test applies each mesh's default position morphs, including the player's
mouth shapes. The [garden shader](../../game/features/garden/garden_vertex.gdshaderinc)
and [Christmas shader](https://github.com/nooken-dev/nooken-plugins/blob/main/plugins/christmas/godot/motion.gdshaderinc)
move particles from shared launch positions. For the five emitters listed
in [the reader](glb.mjs), tags 25–26 and 9–11 respectively group particles by
motion seed. Duplicates within a trajectory still fail, as do duplicate
lights with different brightness phases.

## Limits

Checks compare all primitives of a single mesh in its local coordinates.
They do not compare separate nodes, instances or runtime overlays, apply
skin or node transforms, or simulate animation and rendering. The reader
checks the metadata used here and does not validate the entire glTF schema.
Finite ray sampling can miss narrow sightlines. Larger gaps, smaller patches,
import quantization, material transparency and motion can all affect flicker.
Inspect repaired assets in the game at multiple camera angles and distances.

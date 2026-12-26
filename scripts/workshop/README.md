# Landside studio pieces

The game imports these GLBs directly. Edit the [studio masters](../../assets/studio/README.md) and export them from the repository root. The original `bake.py` builds earlier designs and overwrites the hand-finished surfaces.

~~~powershell
& 'C:\Program Files\Blender Foundation\Blender 5.2\blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python scripts/art/export_props.py -- pdf sheet model mail sorter plotter nas toolbox
node scripts/workshop/verify.mjs --render
~~~

Select individual pieces by listing just their IDs after the double dash. Geometry uses metres and faces +Z in Godot. Material selectors, baked contact shading and six dye palettes are shared with the object library.

The verification step copies only the art and shaders into an isolated Godot project in target/workshop. It checks the meshes against scripts/workshop/catalog.json, advances all three machines through 49 animation poses, retriggers them, and inspects four quadrants of every display and the moving photograph. Omit --render for headless checks. Set GODOT to override the executable path.

## Using these pieces

- Workshop.make(kind, style) returns a Node3D with its pivot at floor level.
- Workshop.pulse(machine) signals an operation. Short bursts speed up the feed and preserve the current stroke.
- Workshop.set_print(plotter, texture) attaches a real picture to the sheet in the output tray. Pass null to restore the island print.
- Screen on each machine accepts a material override. Its default material shows the machine’s function. The pulse animation leaves custom displays alone.

The model file prop is an original scale ferry with a lofted hull. Real imported geometry belongs to the inspection view. The machines only present jobs signalled by gameplay.


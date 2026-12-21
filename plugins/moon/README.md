# Moon

Choose **Moon** in the dock or Travel. The [island guide](../../docs/IslandGuide.md#fly-to-the-moon) covers building, travel and the habitat.

This is a first-party Godot extension. Select `moon` with `PUFFIN_EXTERNAL_PLUGINS` when building or use the [source package](../README.md). It uses no network permissions or external content. Its models, starfield, shaders, terrain, cabin, starter layout, flight and artwork are under `godot/`.

The native bridge reads the plugin's `catalog.json` and `areas.json` at compile time so saves remain readable even with the Godot extension disabled. Rebuild the bridge when changing either file. The host supplies shared inventory, navigation, lighting, accessibility and profile storage.

The surface uses metres of longitude at the equator and metres along a meridian. Its circumference is 120 m. The build belt keeps houses away from the polar singularities and leaves a clear crossing at the map boundary. The paint shader and camera use the same elevation function. Materials and the illustrated sky are continuous across the join.

Run [Moon QA](../../tests/README.md) with an isolated profile. `res://qa/miniatures.gd` accepts `-- --moon` for the Builder atlas.

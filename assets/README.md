# Landside artwork

Use Blender 5.2.3 LTS for byte comparisons. Edit the source scene, export it and review the result in Godot. Commit the source and its runtime files together. The model exporters read the saved meshes and attributes without rebuilding their shapes. Keep the Blender scenes outside the game export.

Open the [art gym](../tests/game/gym/README.md) to compare silhouettes, poses, materials and UVs in the game renderer. On a prepared Windows build, run `node scripts/gym.mjs`.

## Find a model

| Library | What to edit |
| --- | --- |
| [Objects](objects/README.md) | Desks, electronics, furniture, containers, doors and display props |
| [Studio](studio/README.md) | Workshop and meeting equipment, board, cabinet, keypad, printer, cinema frame, compass enamel, console and small fittings |
| [Garden and indoors](garden/README.md) | Garden furniture, planting, fittings, textiles and patterns |
| [Island](scenery/README.md) · [Coast](coast/README.md) | Houses, trees, boats, shoreline, meadow, water and waterfall |
| [Regions and streams](regions/README.md) | Island landmarks, moving parts, foam and watercourse edges |
| [Characters](characters/README.md) | Kitt and the portal, residents, birds, insects, Hermes, Harbor Robot and face artwork |
| [Clothes and props](people/Wearables.md) · [Accessories](accessories/README.md) | Crew equipment, attention animations, pendant, watch and headset |
| [Gust](gust/README.md) | Curved travel tunnel and flying leaves |
| [Christmas](christmas/README.md) | Festive objects, mechanisms and snow globe glass |
| [Office](office/README.md) · [Moon](moon/README.md) | Locations, furniture, travel hardware, vehicles and lunar relief |
| [Snapmaker](snapmaker/README.md) · [Harbor Notes](harbor-notes/) | Miniature print platform and the packaged harbor marker |

In the game, a metre is one world unit. Keep motion pivots, attachment markers, mesh names and the meaning of each UV layer intact. Several shaders store dye indices and animation data in UV cells. Check the library guide before unwrapping. Image artwork uses its own coordinates. Many materials use linear vertex paint so finishes can share one draw.

Editable solids come from these libraries. The renderer also uses flat surfaces for live windows and artwork, shadow and light volumes, dynamically placed flooring, weather and paths. Those have to follow current content, lighting or player input.

## Verify a change

Run at the repository root. Set `BLENDER` to an absolute executable path if needed. Append library directory names to the first command to check a subset, such as `studio objects`. The full check includes the ZIP samples.

```sh
python3 tests/assets/check_sources.py
node --test tests/assets/test-cases.mjs
node tests/assets/test-glb.mjs
```

The [geometry checks](../tests/assets/README.md) identify bad exports before import. Also inspect the actual game with [a disposable profile](../tests/README.md). Compare both sides of each model at walking, building and close viewing distances. Check moving parts through their full range and view glass, fine patterns, screens and overlays as the camera moves. Use the same hardware, settings and route in the performance comparison.

## Refresh the catalog

On a Windows development setup, run `node scripts/build-native.mjs --dev --refresh-art`. The base pass writes the main sheets and printer. Separate passes refresh the console, meeting objects, staged first-party miniatures, builder tiles and plan images. A custom plugin source stays untouched.

Reimport the new sheets before exporting [inventory and display artwork](../tests/game/preview_items.gd) for the offline guide. Run the script as `res://qa/preview_items.gd` with Christmas staged. Compare the images and item order in `target/godot/preview-items` with [the guide assets](../docs/ui-preview/assets/). The [character portrait script](../tests/game/character_portraits.gd) renders the companion images. The [test guide](../tests/README.md) describes the Office and Moon captures. Follow the [preview guide](../docs/ui-preview/README.md) after updating the artwork.

# Nooken plugin sources

See the [plugin manual](../docs/Plugins.md) for installation, permissions and the ZIP format. Follow the [UI guide publishing checklist](../docs/ui-preview/README.md#publish-a-ui-plugin-guide) when building a new UI plugin.

| Source | What it provides |
| --- | --- |
| [Phone](phone/) | Quick controls, updates, camera, photo album, and Cove Radio |
| [Christmas](christmas/) | Seasonal Builder pieces, layouts, and decorations |
| [Hermes Agent](hermes/) | An animated visitor that opens the official dashboard and reflects local run activity |
| [Office](office/) | Two indoor floors, working elevators, and location-specific Builder pieces |
| [Moon](moon/) | Rocket flights, a walkable globe, a furnished habitat and eight lunar Builder pieces |
| [Snapmaker U1](snapmaker/) | Printer pairing, status, and print-file viewers |
| [Tailscale](tailscale/) | Tailnet controls and the wearable pendant |
| [Neutral UI](neutral-theme/) | Installable shadcn/ui-inspired game theme with Geist and light and dark appearances |
| [Clearline](clearline/) | Installable calm interface with white pill bars around the screen, a movable bar HUD, and Menu and Settings in one window |
| [Neutral UI](neutral-theme/) and [Harbor Paint](harbor-paint/) | Examples of themes players can install from ZIP |
| [Harbor Robot](harbor-robot/) | A playable character with a complete set of [named animation clips](../docs/CharacterAnimations.md) |

Christmas, Hermes Agent, Office, Moon, Snapmaker U1, and Tailscale use Nooken's internal Godot interfaces. Their versioned source archives are build inputs. Linux development updates include Hermes Agent, Office, Moon, and Snapmaker U1. Core-only builds include Phone and the plugins in `game/plugins/bundled/`. Manage these extensions under **Settings → Integrations → Plugins**. Test fixtures and the example Wasm guest live under [tests](../tests/).

To package a first-party extension, update its `manifest.json` version and set `min_game_version` to the first Nooken release with the base features it uses. Use `build_api: 2`. The build checks compatibility before staging the extension. Run one command from the root.

```sh
python3 scripts/package-plugin.py christmas
python3 scripts/package-plugin.py hermes
python3 scripts/package-plugin.py office
python3 scripts/package-plugin.py moon
python3 scripts/package-plugin.py snapmaker
python3 scripts/package-plugin.py tailscale
```

Each command writes one `puffin-<name>-<version>-source.zip` to `target/plugins/`. To use a release, unpack it under a trusted source directory and set `NOOKEN_PLUGIN_SOURCE` to that directory. Set `NOOKEN_EXTERNAL_PLUGINS` to a comma-separated selection, `all` for every available extension, or `none` for the core game. Then run the usual launcher or platform build. For example, after unpacking the Christmas ZIP under `~/puffin-plugins`, run:

```sh
NOOKEN_PLUGIN_SOURCE="$HOME/puffin-plugins" NOOKEN_EXTERNAL_PLUGINS=christmas bash scripts/launch/linux.sh
```

The build stages selected scripts and assets in the Godot project. Local Linux development and Windows `Setup.cmd --dev` include available extensions by default. Packaged Windows and macOS builds take the same selection variables.

## Neutral UI

See the [interface recipes](../docs/Plugins.md#interface-recipes) for installation and the interactive preview. Rebuild the bundled archive after changing the source.

```sh
python3 scripts/package_interface_theme.py --source plugins/neutral-theme --output game/assets/art/samples/addons/neutral-theme.zip
```

## Clearline

Install [clearline.zip](../game/assets/art/samples/addons/clearline.zip) from **Settings → Integrations → Plugins → Install from ZIP**. Open **Clearline settings** and enable it. To try it first, open the [Clearline chapter of the offline UI guide](../docs/ui-preview.html#guide-clearline) and select **Preview Clearline**. Right-click any bar to move or resize it in **Edit layout**.

Rebuild the bundled archive after changing the theme source.

```sh
python3 scripts/package_interface_theme.py --source plugins/clearline --output game/assets/art/samples/addons/clearline.zip
```

## Local build extensions

A Linux build can include your own extension that uses the same internal Godot interfaces. Put it in `~/.local/share/puffin-bay/extensions/<name>/` with a `manifest.json` and a `godot/plugin.gd`, following the first-party layout. The folder name uses lowercase letters, digits and underscores and must differ from the first-party names. The manifest ID is `local.<name>`. Set `build_api` to `2` and include `name`, `description`, `version`, `min_game_version`, and a `badge` from `game/assets/badges`. The Node script implements `activate(app, host)` and `deactivate()`. The build skips incompatible local extensions and reports the reason in the build log.

The next `scripts/launch/linux.sh` build or **Build on this device** update stages it, and it appears in **Settings → Integrations → Plugins** like a first-party extension. Local extensions start enabled and each has its own saved choice. Set `NOOKEN_LOCAL_PLUGINS` to use another folder. Core-only builds (`NOOKEN_EXTERNAL_PLUGINS=none`) leave local extensions out, and QA builds include them only when `NOOKEN_LOCAL_PLUGINS` is set. Local extensions run with the game's full access, so install only code you trust.

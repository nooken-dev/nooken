# Puffin Bay plugins

Use **Settings → Plugins → Install from ZIP…** to install an add-on. Review its permissions and select **Enable**. Open **Phone → Island → Add-ons** to use its commands, models, characters, and wearables.

The bundled **Puffin Watch** and **VR Headset** are enabled by default. You can disable either during play and re-enable it to restore your saved wear choice. Disabling **VR Headset** hides 3D app screens and releases their controls. Running apps remain available in flat windows and the dock, and 3D placements return when you wear the headset again.

To update an add-on, import a new ZIP with the same plugin ID and a new version. The replacement starts disabled so you can review its permissions again. Share release ZIPs directly. The game checks the package format during local installation, with publisher verification left to the player.

## Package format

Put `plugin.json` at the root of a ZIP. This example declares one model and its icon.

```json
{
  "id": "example.seaside",
  "name": "Seaside pieces",
  "version": "1.0.0",
  "api": 1,
  "description": "A small lighthouse for the island.",
  "models": [
    {
      "id": "lighthouse",
      "name": "Lighthouse",
      "asset": "models/lighthouse.glb",
      "icon": "icons/lighthouse.png"
    }
  ]
}
```

- Give your package a unique, stable, dotted ID such as `yourname.seaside`. Use lowercase letters, digits, hyphens, and underscores, and begin each segment with a letter or digit. The `puffin.` namespace is reserved for bundled plugins.
- `name`, `version`, and `api` are required. Use a version like `1.0.0` and set `api` to `1`. `description` and a package-level `icon` are optional.
- Each contribution has a unique lowercase `id` starting with a letter, a display `name`, and an optional `icon` path. IDs are unique across all groups in one package. Icons are static PNGs up to 256 × 256 with compressed metadata such as embedded ICC profiles removed.
- Use relative, case-sensitive paths inside the archive. Use letters, digits, hyphens, underscores, and dots in filenames and folder names. A package can include up to 20 contributions and 64 ZIP entries, up to 16 MiB compressed and 24 MiB expanded. An optional `LICENSE`, `LICENSE.txt`, or `README.txt` can go at the root.

| Manifest array | Extra fields | In the game |
| --- | --- | --- |
| `commands` | A `wasm` module on the package | Choose **Run** to send the command ID to the module. |
| `models` | `asset` pointing to a GLB | Choose **Place nearby** to display the model in the current area. |
| `characters` | `asset` pointing to a GLB | Choose **Place nearby** to display a static character. |
| `wearables` | `asset` pointing to a GLB and `socket` | Choose **Wear** to attach the model. Supported sockets are `left_wrist`, `right_wrist`, and `head`. |

### Models and wearables

Export a self-contained binary glTF 2.0 (`.glb`) with one scene, static triangle meshes, core glTF materials, and embedded PNG textures. Turn off Blender custom properties, animations, skins, morph targets, cameras, and glTF extensions. Keep each GLB at most 8 MiB, with at most 48 nodes, 24 meshes, 40 surfaces, and 30,000 triangles including mesh instances. Embedded textures may be up to 1,024 pixels per edge and 2,097,152 pixels total per GLB.

The game scales down placed models to fit within 2.4 m in height and 0.66 m in horizontal radius. A wearable keeps its authored origin. Place that origin at the attachment point when modeling and keep the geometry within 0.34 m for a wrist or 0.62 m for the head. Placed and worn add-on models are temporary displays. They go away when their plugin is disabled or the play session ends.

## WebAssembly events

Put the path to a core WebAssembly module in `wasm`. List the events you subscribe to in `events` and the privileges you need in `permissions`. The game runs Wasm on a background worker. Each event gets a fresh instance, and the module uses only the input and output described here. Compile for `wasm32-unknown-unknown` when using Rust. The guest requires exported `memory`, an import-free module, and an explicit entry point in place of a Wasm start function.

| Event | How it runs | Fields in `data` |
| --- | --- | --- |
| `enabled` | Sent when the plugin becomes active. | Empty object |
| `command` | Sent when the player chooses **Run**. | `command` is the manifest command ID. |
| `area_entered` | Subscribe to receive changes of area. | `indoors` is a boolean. |
| `item_used` | Subscribe to receive supported island item interactions. | `kind` is the item kind. |
| `interval` | Subscribe to receive a tick about every two seconds. | Empty object |

An event is UTF-8 JSON. A command can receive `{"api":1,"event":"command","data":{"command":"hello"}}`. When `system_metrics` is allowed, the top-level `metrics` object carries `cpu_percent`, `memory_total_bytes`, `memory_available_bytes`, `disk_total_bytes`, and `disk_available_bytes`. Unavailable readings are `null`.

| Permission | Use |
| --- | --- |
| `notifications` | Return a `notice` string of up to 140 characters to show an in-game message. |
| `hud` | Return a `status` string of up to 80 characters for a line on the island HUD. Return an empty `status` to clear it. |
| `system_metrics` | Include aggregate CPU, memory, and disk measurements in the event sent to the module. |

For each invocation, the host calls `puffin_alloc(len: i32) -> i32` and writes the event at the returned byte offset. It then calls `puffin_event(ptr: i32, len: i32) -> i64`. Return `0` for no reply, or pack the reply pointer in the high 32 bits and length in the low 32 bits. A reply is a UTF-8 JSON object, such as `{"notice":"Hello from an add-on!"}`. The guest module can be up to 1 MiB. Each event and reply can be up to 16 KiB. Each invocation has up to 8 MiB of linear memory and 500,000 Wasmi fuel units.

## Build the Hello Island sample

The sample adds a **Say hello** command. It exercises both an on-screen notification and a HUD status line. Copy the sample’s files to start your own Rust guest. [Manifest](../tools/plugins/hello/plugin.json) · [Rust source](../tools/plugins/hello/src/lib.rs)

From the Puffin Bay checkout, run these commands with Rust 1.94 or later and Python 3.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --manifest-path tools/plugins/hello/Cargo.toml \
  --target wasm32-unknown-unknown --target-dir target/plugins/hello
python3 -m zipfile -c target/plugins/hello-island.zip tools/plugins/hello/plugin.json \
  target/plugins/hello/wasm32-unknown-unknown/release/puffin_hello.wasm
```

Import `target/plugins/hello-island.zip` in **Settings → Plugins**. Enable **Hello Island**, then choose **Run** next to **Say hello** in **Phone → Island → Add-ons**. Return to the island to see the status line. Share the same ZIP with other players.

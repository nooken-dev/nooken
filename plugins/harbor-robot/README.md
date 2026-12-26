# Harbor Robot

Harbor Robot is a playable maintenance robot for Landside 1.1.0 and later.
[Install the sample ZIP](../../game/assets/art/samples/addons/harbor-robot.zip)
from Settings → Integrations → Plugins. Enable it, open Harbor Robot and
choose Preview → Play as character.

## Artwork and motion

Open [harbor-robot.blend](../../assets/characters/harbor-robot.blend)
and use the [character exporter](../../assets/characters/README.md)
with `-- harbor-robot` to update [harbor-robot.glb](harbor-robot.glb).
Version 1.1.2 adds a rain hood over a smiling visor, a signal panel,
striped cuffs and a numbered service plate. The painted panels share one
embedded PNG. Matching left and right pieces reuse the same UV islands.
The helmet uses the head joint. The arms, legs and other attachments move
with their parent nodes.

Keep the six attachment markers and the 31 named actions when exporting.
The [animation guide](../../docs/CharacterAnimations.md) covers rig setup,
clip names, sockets and export limits.

## Package the sample

Run `python3 plugins/harbor-robot/build.py` from the repository root.
It packages the current [manifest](plugin.json) and GLB at the ZIP root.
The [plugin test](../../tests/game/plugins_test.gd) installs the archive,
exercises the character and checks updates.

Choose a new package ID in the manifest before distributing your own
character. See [playable character packages](../../docs/Plugins.md#playable-characters).

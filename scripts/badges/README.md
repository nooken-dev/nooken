# Puffin Bay app art

Run `node scripts/badges/bake.mjs` from the repository root to regenerate the 128 × 128 native app badges and the 256 × 256 game emblem in `game/badges`. Standalone SVGs use the stock colors from `game/config.d/ui-colors.toml`. The game reads the named roles from `ui-icons.toml` so the same artwork can repaint with local palette changes.

Each motif is drawn in a 96 × 96 view box. The `tile` helper in `draw.mjs` gives it a rounded enamel face, a lower bevel and a reflected highlight. Apricot, turquoise and other tile colors share named palette roles with the objects on top.

Run `node scripts/badges/gallery.mjs` to create `target/badges/gallery.html`. The gallery shows the regenerated badges and the control symbols from `game/ui/ink.gd` on the game's light and dark surfaces. Check both 28 px and 31 px previews to see how details hold up on compact and large HUD shortcuts.

Run `node scripts/badges/verify.mjs` to import the SVGs with Godot in an isolated project. The checks validate dimensions, transparent margins and centre opacity. Double-resolution proofs are saved under `target/badges/proofs`. Pass a Godot console executable path as an optional argument or set the `GODOT` environment variable.

# Cove Radio sleeve illustrations

These thirteen full-bleed prints are drawn from original vector paths. The layered skies, cut-paper silhouettes and small flecks are generated locally, without external imagery, installed fonts or network access. The deliverables are opaque 512 × 512 RGB PNG files in `plugins/phone/godot/art`. The radio UI supplies its own mask and vinyl disc.

## Rebuild and verify

Run the following commands from the repository root with Node.js and Godot 4.8 available. Set `GODOT` to the console executable if it lives outside the standard local GameOS tools directory.

- `node scripts/record_art/bake.mjs` renders all thirteen prints in a private headless project. Add names such as `low_tide dew` to proof a subset.
- `node scripts/record_art/bake.mjs --check` compares fresh renders with the installed PNGs.
- `node scripts/record_art/bake.mjs --publish` copies the complete set to the game after verification.

The script keeps intermediate files inside the ignored `scripts/record_art/.proof` directory. Each cover is rasterized at twice its delivered size, then printed with seeded paper grain and slight ink registration differences. The checks cover opacity, dimensions, luminance variation, distinct images and a byte-for-byte PNG decode. The main game project stays closed.

Inspect `.proof/proof.png` at 285 pixels per sleeve and `.proof/small.png` at 48. The upper strip uses Lanczos downsampling. The lower strip shows direct bilinear filtering. For similarly clean thumbnails in the game, use mipmaps or a prefiltered 48-pixel copy.

## Plates

| Sleeve | Drawing |
| --- | --- |
| Low Tide | Sunrise puffin on the breakwater |
| Postcard from the Pier | Sealed letter, pillar box and sailboat |
| Cove Walk | Lighthouse and winding dune trail |
| Paper Boats | Folded flotilla with two fish |
| First Sprout | Ladybird on a seedling |
| Tidepool | Sea star and scallop among kelp |
| Dock Lights | The waterside café after sunset |
| Lantern Lane | Paper lantern with the island seedling crest |
| India Ink | Red-crowned crane over the evening shore |
| Blueprint Blue | Brass drafting compass and cottage elevation |
| Morning Dew | A tiny island caught in a hanging drop |
| In the Mist | Stag among the pines |
| Low Orbit | A ringed planet above the observatory |

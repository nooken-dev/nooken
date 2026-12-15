# Puffin Bay app art

Run `node tools/badges/bake.mjs` from the repository root to regenerate the fourteen 128 × 128 phone badges and the 256 × 256 game emblem in `island/badges`. The illustrations use original vector paths, gradients and simple transforms. They require no external fonts or packages.

Run `node tools/badges/verify.mjs` to import the SVGs with Godot in an isolated project. The checks validate dimensions, transparent margins and centre opacity. Double-resolution proofs are saved under `target/badges/proofs`. Pass a Godot console executable path as an optional argument or set the `GODOT` environment variable.

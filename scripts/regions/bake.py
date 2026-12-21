"""Bake original island scenery under an isolated background Blender."""

import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(here), str(here.parent / "scenery")]

import craft
import landmarks
import terrain

craft.out = here.parents[1] / "game/world/regions"
craft.out.mkdir(parents=True, exist_ok=True)

major = {key: getattr(landmarks, key) for key in ("coral", "alpine", "autumn", "mist")}
models = {
    **major,
    **{f"{key}_cay": (lambda style=key: terrain.cay(style)) for key in major},
    "peaks": terrain.peaks,
    "gondola": landmarks.gondola,
}
selected = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
for key in selected or models:
    craft.reset(key)
    models[key]()
    bvh = craft.bake(key, 6 if key in major else (0 if key == "peaks" else 3), 0.489, 0.46)
    if key in major:
        terrain.wash(key, bvh)

"""Bake optional Puffin Bay landscaping in an isolated Blender process."""

import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(here), str(here.parent / "scenery")]

import craft

craft.out = here.parents[1] / "game/features/garden"
craft.out.mkdir(parents=True, exist_ok=True)

models = {
    "koi_pond": "coast",
    "cherry_tree": "nursery",
    "rose_arch": "nursery",
    "garden_bench": "carpenter",
    "parasol": "carpenter",
    "hedge": "nursery",
    "tulips": "nursery",
    "sunflowers": "nursery",
    "stepping_stones": "coast",
    "picnic": "carpenter",
    "stone_lantern": "coast",
    "windmill": "carpenter",
}
selected = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
if selected == ["--list"]:
    print(" ".join(models))
else:
    for key in selected or models:
        if key not in models:
            raise ValueError(f"Unknown model {key!r}")
        craft.reset(key)
        getattr(__import__(models[key]), key)()
        craft.bake(key, 7, 0.173, 0.406)

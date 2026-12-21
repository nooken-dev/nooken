"""Bake the original interiors collection in an isolated Blender process."""

import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(here), str(here.parent / "scenery")]

import craft

craft.out = here.parents[1] / "game/features/interiors"
craft.out.mkdir(parents=True, exist_ok=True)

MODELS = {
    "wall_shelf": "wall",
    "hanging_vines": "botanic",
    "wall_clock": "wall",
    "wall_light": "wall",
    "calendar": "wall",
    "book_divider": "joinery",
    "desk_chair": "joinery",
    "workbench": "joinery",
    "floor_plant": "botanic",
    "tea_table": "joinery",
}

if __name__ == "__main__":
    selected = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    if selected == ["--list"]:
        print(" ".join(MODELS))
    else:
        for name in selected or MODELS:
            if name not in MODELS:
                raise ValueError(f"Unknown model {name!r}")
            craft.reset("Lantern " + name)
            getattr(__import__(MODELS[name]), name)()
            craft.bake(name, 8, 0.153, 0.44)

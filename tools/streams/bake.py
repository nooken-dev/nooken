"""Small instanced models for connected streams and flowerbeds, in Y-up metres."""

import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(here), str(here.parent / "scenery")]

import craft
import planting
import watermill

names = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
base = here.parents[1]
if "--scratch" in names:
    base = base / "target" / "streams"
    names.remove("--scratch")
craft.out = base / "island" / "streams"
craft.out.mkdir(parents=True, exist_ok=True)

models = {
    "pebbles": watermill.pebbles,
    "rushes": watermill.rushes,
    "deck": watermill.deck,
    "steps": watermill.steps,
    "lotus": planting.lotus,
    "moss": planting.moss,
    "clover": planting.clover,
    "daisies": lambda: planting.wildflowers("daisies"),
    "buttercups": lambda: planting.wildflowers("buttercups"),
    "poppies": lambda: planting.wildflowers("poppies"),
    "lavender": planting.lavender,
}
for name in names or models:
    craft.reset("Streams / " + name)
    models[name]()
    craft.bake(name, 7, 0.084, 0.359)

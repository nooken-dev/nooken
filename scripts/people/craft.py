"""Build the neighbors. The playable courier is authored in assets/people/Courier.blend."""

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from mesh import bake
import neighbors
import assistants
import agent_axolotl
import agent_owl

argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
samples = 0 if "fast" in argv else 14
if "player" in argv:
    raise SystemExit("Use export_kitt.py with assets/people/Kitt.blend for the player")
if not argv or argv == ["fast"] or "otter" in argv:
    neighbors.otter()
    bake("otter", samples)
if not argv or argv == ["fast"] or "puffin" in argv:
    neighbors.puffin()
    bake("puffin", samples)
for name in assistants.CAST:
    if not argv or argv == ["fast"] or name in argv:
        assistants.make(name)
        bake(name, samples)
for name, build in (("owl", agent_owl.make), ("axolotl", agent_axolotl.make)):
    if not argv or argv == ["fast"] or name in argv:
        build()
        bake(name, samples)

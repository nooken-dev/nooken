"""Build the islanders. Run Blender in background mode with this as --python."""

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from mesh import bake
import player
import neighbors

argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
samples = 0 if "fast" in argv else 14
if not argv or argv == ["fast"] or "player" in argv:
    player.build()
    bake("player", samples)
if not argv or argv == ["fast"] or "otter" in argv:
    neighbors.otter()
    bake("otter", samples)
if not argv or argv == ["fast"] or "puffin" in argv:
    neighbors.puffin()
    bake("puffin", samples)

"""Run in Blender background mode to regenerate the original Puffin Bay models."""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from clay import shop
import devices, media, storage, interior, network, cottage, roof, u1

recipes = {**devices.RECIPES, **media.RECIPES, **storage.RECIPES, **interior.RECIPES, **network.RECIPES, **cottage.RECIPES, **roof.RECIPES,
           'printer': (u1.printer, u1.SIZE)}
args = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
names = [a for a in args if not a.startswith('-')] or recipes.keys()
for name in names:
    make, size = recipes[name]
    shop.reset(name, size)
    make()
    if name in media.RECIPES or name in storage.RECIPES or name in ['plant','lamp_desk','rug']:
        shop.fit()
    shop.bake(with_ao='--fast' not in args)

"""Rebuild the studio add-on with Blender's own background Python."""
from pathlib import Path
import importlib
import json
import sys

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(HERE), str(HERE.parent / "objects")]
import clay

clay.OUT = HERE.parents[1] / "island" / "workshop" / "meshes"
clay.OUT.mkdir(parents=True, exist_ok=True)

def refine_panels(batch):
    """Localise contact shading to the edge of each broad sheet-metal panel.

    The rounded boxes have long triangles radiating from the cap centre.
    Bisection only on broad, planar surfaces prevents the shadow of a button
    or roller from stretching across them. Keep the same material and draw.
    """
    out = []
    middle = {}
    def split(a, b, c):
        edges = ((a,b,c),(b,c,a),(c,a,b))
        p,q,r = max(edges, key=lambda edge:(batch.pos[edge[0]]-batch.pos[edge[1]]).length_squared)
        if (batch.pos[p]-batch.pos[q]).length_squared <= .136**2:
            out.append((a,b,c))
            return
        edge = (min(p,q),max(p,q))
        if edge not in middle:
            middle[edge] = len(batch.pos)
            batch.pos.append((batch.pos[p]+batch.pos[q])*.5)
            batch.normal.append(batch.normal[p])
            batch.uv.append(batch.uv[p])
            batch.col.append(batch.col[p])
        mid = middle[edge]
        split(p,mid,r)
        split(mid,q,r)
    for face in batch.faces:
        normal = batch.normal[face[0]]
        if len(face) in (3,4) and normal.y>-.98 and all(normal.dot(batch.normal[k])>.99999 for k in face):
            split(face[0],face[1],face[2])
            if len(face)==4:
                split(face[0],face[2],face[3])
        else:
            out.append(face)
    batch.faces = out


catalog = json.loads((HERE / "catalog.json").read_text(encoding="utf-8"))
options = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
for kind in [opt for opt in options if not opt.startswith("-")] or catalog.keys():
    spec = catalog[kind]
    module = "documents" if spec.get("file") else ("caddy" if kind == "toolbox" else "machines")
    clay.shop.reset(kind, spec["size"])
    getattr(importlib.import_module(module), kind)()
    if spec.get("file") or kind == "toolbox":
        clay.shop.fit()
    if not spec.get("file"):
        refine_panels(clay.shop.batches["Craft"])
    clay.shop.bake(with_ao="--fast" not in options)

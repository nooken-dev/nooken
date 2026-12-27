"""Bake and replay Rabbit's runtime mesh selection and texture atlases."""

import ctypes as ct
from ctypes.util import find_library
from hashlib import sha256
from pathlib import Path

import bpy
import numpy as np


# Target triangles and maximum error in metres before the island actor scale.
BUDGET = {"body": (6800, .0035), "sweater": (1500, .005),
          "trousers": (1600, .007), "shoes": (1300, .008)}
ATLAS_SIZE = {"body": 1024, "sweater": 1024, "trousers": 512, "shoes": 512}


def simplifier():
    """Find the Meshoptimizer library shipped with the authoring build."""
    binary = Path(bpy.app.binary_path).resolve().parent
    candidates = [binary / directory / filename
                  for directory in (".", "blender.shared", "lib", "../Resources/lib")
                  for filename in ("meshoptimizer.dll", "libmeshoptimizer.so", "libmeshoptimizer.dylib")]
    system = find_library("meshoptimizer")
    library = next((str(path) for path in candidates if path.is_file()), system)
    if not library:
        raise RuntimeError("Refreshing Rabbit's mesh selection requires the Meshoptimizer shared library")
    lib = ct.CDLL(library)
    pointer, size = ct.c_void_p, ct.c_size_t
    reduce = lib.meshopt_simplifyWithAttributes
    reduce.argtypes = (pointer, pointer, size, pointer, size, size, pointer, size, pointer,
                       size, pointer, size, ct.c_float, ct.c_uint, pointer)
    reduce.restype = size
    cache = lib.meshopt_optimizeVertexCache
    cache.argtypes = (pointer, pointer, size, size)
    cache.restype = None
    return reduce, cache


def mesh_edges(faces, weld):
    geometry = weld[faces]
    edges = np.concatenate((geometry[:, [0, 1]], geometry[:, [1, 2]], geometry[:, [2, 0]]))
    keys, group, count = np.unique(np.sort(edges, axis=1), axis=0,
                                   return_inverse=True, return_counts=True)
    direction = np.bincount(group, np.where(edges[:, 0] < edges[:, 1], 1., -1.))
    invalid = keys[(count != 2) | (direction != 0.) | (keys[:, 0] == keys[:, 1])]
    return keys, invalid


def reduced_faces(name, points, normals, uv, faces, bones, weights, morphs, reduce, cache):
    points = np.ascontiguousarray(points, dtype=np.float32)
    faces = np.ascontiguousarray(faces, dtype=np.uint32)
    skin = np.zeros((len(points), 24))
    np.add.at(skin, (np.arange(len(points))[:, None], bones), weights)
    expression = np.zeros((len(points), 3))
    for i, morph in enumerate(morphs[:3]):
        expression[:, i] = np.linalg.norm(morph["POSITION"], axis=1)
    attr = np.ascontiguousarray(np.column_stack((normals, uv, skin, expression)), dtype=np.float32)
    normal_error = .032 if name == "body" else .015
    importance = np.array([normal_error] * 3 + [.13] * 2 + [.06] * 24 + [1.] * 3, dtype=np.float32)
    _, weld = np.unique(points.round(6), axis=0, return_inverse=True)
    source_edges, invalid = mesh_edges(faces, weld)
    if invalid.size:
        raise ValueError(f"Rabbit {name}: source geometry is not closed")
    euler = len(np.unique(weld[faces])) - len(source_edges) + len(faces)
    lock = np.zeros(len(points), dtype=np.uint8)
    if name == "body":
        x, y, z = points.T
        face = (y > .954) & (y < 1.393) & (z > .163)
        paws = (abs(x) > .338) & (y < .574) & (y > .366)
        # The silhouette and blink relief need more samples at conversational distance.
        priority = 1 << 2
        lock[np.isin(weld, weld[face | paws])] = priority
    candidate = np.empty_like(faces)
    triangles, error = BUDGET[name]
    # Absolute distance is in fitted model metres instead of a fraction of the bounds.
    absolute_error = 4
    for _ in range(6):
        count = reduce(candidate.ctypes.data, faces.ctypes.data, faces.size, points.ctypes.data,
                       len(points), points.strides[0], attr.ctypes.data, attr.strides[0],
                       importance.ctypes.data, len(importance), lock.ctypes.data,
                       triangles * 3, error, absolute_error, None)
        result = candidate[:count // 3]
        edges, invalid = mesh_edges(result, weld)
        if not invalid.size and len(np.unique(weld[result])) - len(edges) + len(result) == euler:
            ordered = np.empty(result.shape, dtype=np.uint32)
            cache(ordered.ctypes.data, result.ctypes.data, count, len(points))
            if ordered.max() > np.iinfo(np.uint16).max:
                raise ValueError(f"Rabbit {name}: the source indices exceed 16 bits")
            print(f"Rabbit {name}: {len(faces)} -> {len(ordered)} triangles")
            return ordered.astype("<u2")
        if not invalid.size:
            break
        # Keep the local ring when an edge collapse would pinch a cloth wall or a seam.
        adjacent = source_edges[np.isin(source_edges, invalid).any(axis=1)]
        lock[np.isin(weld, adjacent)] |= 1
    raise ValueError(f"Rabbit {name}: could not reduce the mesh without changing its topology")


class RabbitReduction:
    def __init__(self, path, temp, refresh):
        self.path = path
        self.temp = temp
        self.refresh = refresh
        if refresh:
            self.stored = {}
            self.reduce, self.cache = simplifier()
        else:
            with np.load(path, allow_pickle=False) as data:
                self.stored = dict(data)

    def apply(self, name, points, normals, uv, faces, bones, weights, morphs):
        signature = sha256(faces.astype("<u4").tobytes()).hexdigest()
        key = name + "_source"
        if self.refresh:
            self.stored[key] = np.array(signature)
            self.stored[name] = reduced_faces(name, points, normals, uv, faces, bones, weights,
                                              morphs, self.reduce, self.cache)
        if self.stored[key] != signature:
            raise ValueError(f"Rabbit {name}: refresh the mesh selection with --refresh-rabbit-mesh")
        return self.stored[name]

    def atlas(self, name, blob, mime):
        key = name + "_atlas"
        source_key = key + "_source"
        signature = sha256(blob).hexdigest()
        if self.refresh:
            source = self.temp / (name + (".png" if mime == "image/png" else ".jpg"))
            target = self.temp / (name + "-runtime.jpg")
            source.write_bytes(blob)
            image = bpy.data.images.load(str(source), check_existing=False)
            image.scale(ATLAS_SIZE[name], ATLAS_SIZE[name])
            image.filepath_raw = str(target)
            image.file_format = "JPEG"
            bpy.context.scene.render.image_settings.quality = 91
            image.save()
            bpy.data.images.remove(image)
            self.stored[source_key] = np.array(signature)
            self.stored[key] = np.frombuffer(target.read_bytes(), dtype=np.uint8)
        if self.stored[source_key] != signature:
            raise ValueError(f"Rabbit {name}: refresh the runtime atlas with --refresh-rabbit-mesh")
        return self.stored[key].tobytes()

    def save(self):
        if self.refresh:
            np.savez_compressed(self.path, **self.stored)

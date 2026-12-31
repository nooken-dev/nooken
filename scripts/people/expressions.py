"""Travel expressions for the fixed Red Cap head cage, in rig metres.

Keep the neutral mesh, all UV cuts and the workshop expression library intact.
The lip loops run left corner, upper centre, right corner, lower centre.
"""
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra
from scipy.spatial.transform import Rotation


def smooth(low, high, x):
    u = np.clip((x - low) / (high - low), 0., 1.)
    return u*u*(3. - 2.*u)


def gasp(vertices, uv):
    # The atlas splits the vermilion rim from the cavity, including a
    # duplicated seam at the left corner. Rejoin those copies after posing.
    edge = np.arange(28515, 28692)
    mouth = np.arange(32676, 33922).reshape(14, 89)
    mouth = np.take_along_axis(mouth, np.argsort(uv[mouth, 0]), axis=1)
    cheeks = np.arange(28692, 29660).reshape(11, 88)
    assert np.allclose(uv[edge, 1].max(), .3828125)
    assert np.allclose(vertices[mouth[:, 0]], vertices[mouth[:, -1]])
    assert np.array_equal(vertices[edge[1::2]], vertices[edge[2::2]])
    pose = vertices.copy()
    x, y, z = vertices.T
    # Hinge the chin as a mass. Let the cheek corners descend underneath
    # the nose without dragging the nose, the ears or the bottom of the jaw.
    lateral = np.abs(x - .011)
    jaw = (1. - smooth(.8, .909, y)) * smooth(.03, .15, z) * (1. - smooth(.076, .176, lateral))
    corner = np.exp(-((lateral - .076)/.046)**2 - ((y - .885)/.045)**2) * smooth(.1, .15, z)
    pose[:, 1] -= .022 * jaw + .023 * corner
    pose[:, 2] -= .014 * jaw + .003 * corner

    # Round the opening and give the lower edge a slight asymmetrical arc.
    angle = np.arange(88) * (np.pi / 44)
    u, height = -np.cos(angle), np.sin(angle)
    top = np.maximum(height, 0.)
    bottom = np.maximum(-height, 0.)
    outline = np.column_stack((
        .011 + .0585 * u,
        .852 + .043 * top**.97 - .025 * bottom**.87 + .010 * bottom**5 - .0024 * u,
        .152 + .022 * top**2 + .012 * bottom**2 - .003*u))
    # Ease into the surrounding cheek loops. Preserve a small lip roll,
    # leaving the last loop attached to the underlying lower face.
    v = np.linspace(0., 1., 12)[1:, None, None]
    skin = outline + v*(pose[cheeks[-1]] - outline)
    skin[:, :, 2] += (.005 * np.sin(np.pi*v[:, :, 0]) + .002 * np.sin(2.*np.pi*v[:, :, 0]))
    pose[cheeks] = skin
    pose[edge[0]] = outline[0]
    pose[edge[1:]] = np.repeat(outline, 2, axis=0)

    # Roll the rim into the mouth, then join the unbroken back of the pouch.
    rim = outline[np.arange(89) % 88]
    back = pose[mouth[-1]].copy()
    depth = np.array([.001, .003, .006, .011, .017, .024, .031, .039,
                      .047, .054, .061, .068, .074, .08])[:, None]
    falloff = smooth(.013, .08, depth)[:, :, None]
    wall = np.tile(rim, (len(depth), 1, 1))
    wall[:, :, 2] -= depth
    wall[:, :, 1] += .009 * smooth(.003, .035, depth) * np.r_[height, 0.]
    pose[mouth] = wall + falloff * (back - (rim - [0., 0., .08] + np.outer(np.r_[height, 0.], [0., .009, 0.])))
    # Independent teeth and tongue shells. Keep the teeth at the upper lip.
    pose[37494:38262] = vertices[37494:38262] + [0., .001, .005]
    pose[38262:] = vertices[38262:] + [-.009, -.026, -.003]
    return pose


def glance(vertices):
    # Move the irises together across the curved eye surfaces. They start
    # looking inward by different amounts in the baked portrait.
    pose = vertices.copy()
    for start, centre, travel in ((34504, (-.064, .981, .068), .107),
                                  (35999, (.077, .98, .062), .345)):
        eye = slice(start, start + 1495)
        local = vertices[eye] - centre
        # Narrow the pupils on surprise. Use a rigid gaze rotation so
        # the far eye never folds back on itself at the orbital rim.
        local[:, :2] *= 1. - .115 * smooth(.02, .074, local[:, 2:3])
        pose[eye] = Rotation.from_euler("xy", [.04, travel]).apply(local) + centre
    return pose


def curls(vertices, triangles, regions, weld):
    """Three independent motions on the single continuous hair surface."""
    # Follow the mesh along the curl, including across UV cuts. Every
    # vertex shared with the hat, the ears or the forehead is pinned.
    hair = regions == 2
    assert len(hair) == len(triangles)
    edges = weld[triangles[hair]]
    a, b = edges.ravel(), np.roll(edges, 1, axis=1).ravel()
    roots = np.intersect1d(a, weld[triangles[~hair]])
    points = np.empty((weld.max()+1, 3))
    points[weld] = vertices
    distance = np.linalg.norm(points[a] - points[b], axis=1)
    graph = coo_matrix((distance, (a, b)), shape=(len(points),)*2).tocsr()
    length = dijkstra(graph, directed=False, indices=roots, min_only=True)
    length[~np.isfinite(length)] = 0.
    x, y, z = vertices.T
    nape = smooth(.04, .21, -z)
    free = smooth(.002, .088 + .092 * nape, length[weld])
    # Keep the short hair under the nape still where it touches the collar.
    free *= 1. - (1. - smooth(.83, .91, y)) * (1. - smooth(.12, .204, -z))
    side = np.tanh(10. * x)
    front = smooth(.08, .186, z)
    # The side locks flick outward on the rise. The fringe and the
    # longer curls at the back follow after the head has changed direction.
    outer = free * (1. - .85 * front) * (1. - .72 * nape)
    tips = free * (.74 * front + nape)
    lift = np.column_stack((.013 * side, .026 + .005 * side, -.011 * (1. - nape)))
    lag = np.column_stack((-.006 + .011 * side, .024 - .006 * side, .010 * front - .021 * nape))
    sweep = np.column_stack((.019 + .008 * nape, -.012 * side, -.010 * side))
    for names, motion in [(("LocksUp", "LocksDown"), outer[:, None] * lift),
                          (("TipsUp", "TipsDown"), tips[:, None] * lag),
                          (("LocksRight", "LocksLeft"), free[:, None] * sweep)]:
        assert not motion[triangles[~hair]].any()
        for name, sign in zip(names, (1., -1.)):
            yield name, vertices + sign * motion


def add_expressions(game, mesh, regions):
    part, = mesh["primitives"]
    def data(index, kind, width):
        item = game.doc["accessors"][index]
        view = game.doc["bufferViews"][item["bufferView"]]
        offset = view.get("byteOffset", 0) + item.get("byteOffset", 0)
        return np.frombuffer(game.binary, kind, width*item["count"], offset).reshape(-1, width).copy()

    attrs = part["attributes"]
    vertices = game.field(attrs["POSITION"]).copy()
    assert vertices.shape == (38982, 3) and len(mesh["weights"]) == 34
    uv = data(attrs["TEXCOORD_0"], "<f4", 2)
    triangles = data(part["indices"], "<u2", 1).reshape(-1, 3)
    # Recompute the normal change across both sides of each atlas seam.
    _, weld = np.unique(vertices, axis=0, return_inverse=True)
    weld = weld.ravel()
    def surface(points):
        a, b, c = points[triangles].transpose(1, 0, 2)
        area = np.cross(b-a, c-a)
        accumulation = np.zeros_like(points)
        for corner in triangles.T:
            np.add.at(accumulation, weld[corner], area)
        n = accumulation[weld]
        return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)

    neutral = surface(vertices)
    poses = [("Gasp", gasp(vertices, uv)), ("TrackGate", glance(vertices))]
    for name, posed in poses + list(curls(vertices, triangles, regions, weld)):
        posed = posed.astype(vertices.dtype, copy=False)
        part["targets"].append(dict(POSITION=game.morph(posed - vertices, True),
                                    NORMAL=game.morph(surface(posed) - neutral)))
        mesh["weights"].append(0.)
        mesh["extras"]["targetNames"].append(name)

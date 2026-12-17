"""Sculpted tree boles and wind weights shared by the orchard and nursery bakes."""

from math import atan2, cos, hypot, sin

from craft import T, V, batches, lerp, path, solid, tint

BARK = 29  # Baked grain, with a little reflected light under the canopy.
SIDES = 42


def _join(faces, lower, upper):
    for i in range(len(lower)):
        faces.append((lower[i - 1], lower[i], upper[i], upper[i - 1]))


def _grain(verts, faces, colors, edges, crosswise):
    """Split a strip of quads into a tapered brushstroke, flush with the bark."""
    last = None
    for j, (a, b) in enumerate(edges):
        row = [a]
        if j and j < len(edges) - 1:
            width = 0.059 if crosswise else 0.18
            mid = width * (2.1 + 0.57 * sin(j * 2.1 + a * 0.13))
            for t, value in ((mid - width, 1.), (mid, 0.58), (mid + width, 1.39), (mid + 2 * width, 1.)):
                row.append(len(verts))
                verts.append(verts[a].lerp(verts[b], t))
                colors.append(tint(lerp(colors[a], colors[b], t), value))
        row.append(b)
        if last:
            if len(last) == 2 or len(row) == 2:
                # Converge at an existing corner so the ends leave no T-junctions.
                tip, fan = (last, row) if len(last) == 2 else (row, last)
                faces.extend((tip[0], x, y) for x, y in zip(fan, fan[1:]))
                faces.append((tip[0], fan[-1], tip[1]))
            else:
                faces.extend((last[k - 1], last[k], row[k], row[k - 1]) for k in range(1, len(row)))
        last = row


def _knot(verts, faces, colors, grid, surface, mid, base, size):
    """Inset the heartwood and raised lip into an opening in the trunk itself."""
    border = [(i, base) for i in range(mid - 3, mid + 3)]
    border.extend((mid + 3, j) for j in range(base, base + 3))
    border.extend((i, base + 3) for i in range(mid + 3, mid - 3, -1))
    border.extend((mid - 3, j) for j in range(base + 3, base, -1))
    rim = [grid[p] for p in border]
    arcs = [atan2(2 * (j - base) - 3, i - mid) for i, j in border]
    angle = mid * T / SIDES
    normal = V((cos(angle), 0, sin(angle)))
    # Draw on the curved bark in ring coordinates. Each concentric loop stays
    # inside its rim even where the trunk changes direction.
    def on_bark(u, v):
        i, j = int(u), int(v)
        a = surface[i, j].lerp(surface[i + 1, j], u - i)
        b = surface[i, j + 1].lerp(surface[i + 1, j + 1], u - i)
        return a.lerp(b, v - j)

    for width, relief, lift, shade in (
        (1.00, 0.001, 0.000, "985334"),
        (0.85, 0.011, 0.002, "CF8045"),
        (0.66, 0.016, 0.006, "A45630"),
        (0.55, 0.013, 0.007, "773621"),
        (0.46, 0.009, 0.007, "CC7639"),
        (0.33, 0.010, 0.005, "C16A34"),
        (0.15, 0.010, 0.002, "8C4024"),
    ):
        loop = []
        for a in arcs:
            x = width * (1.86 - 0.43 * sin(a)) * cos(a)
            y = width * sin(a) * (1.0 + 0.065 * sin(a * 3))
            p = on_bark(mid + x + 0.53 * y, base + 1.5 + size * y + lift * 10.)
            loop.append(len(verts))
            verts.append(p + normal * relief)
            colors.append(tint(shade, 0.97 - 0.28 * sin(a)))
        _join(faces, rim, loop)
        rim = loop
    center = len(verts)
    verts.append(on_bark(mid, base + 1.5) + normal * 0.009)
    colors.append("7D3A23")
    for i in range(len(rim)):
        faces.append((rim[i - 1], rim[i], center))


def trunk(species):
    """One continuous fluted base. The ridges spread and twist into five roots."""
    cherry = species == "cherry_tree"
    pine = species == "fir"
    lean = 0.55 if pine else 1.0
    # Height, core radius, root flare, offset along X and Z.
    rings = [
        (-0.026, 0.275, 0.203, 0, 0),
        (-0.011, 0.285, 0.211, 0, 0),
        (0.046, 0.264, 0.167, 0.002, 0.002),
        (0.118, 0.244, 0.113, 0.004, 0.003),
        (0.202, 0.221, 0.078, 0.004, 0.005),
        (0.304, 0.210, 0.042, -0.005, 0.010),
        (0.405, 0.203, 0.023, -0.018, 0.012),
        (0.507, 0.195, 0.014, -0.029, 0.007),
        (0.616, 0.190, 0.008, -0.036, 0.001),
        (0.764, 0.183, 0.004, -0.037, -0.013),
        (1.06 if pine else 0.92, 0.179, 0.000, -0.031, -0.026),
    ]
    if cherry:
        rings.extend([
            (1.10, 0.166, 0, -0.065, -0.027),
            (1.30, 0.155, 0, -0.045, -0.016),
            (1.53, 0.149, 0, 0.022, 0.003),
            (1.79, 0.144, 0, 0.039, -0.031),
            (2.21, 0.073, 0, 0.22, 0),
        ])
    elif not pine:
        rings.extend([(1.13, 0.183, 0, 0.013, -0.030), (1.52, 0.113, 0, 0.052, 0)])
    dark, light = ("753737", "BA7050") if cherry else ("783728", "D88848")
    phase = 2.5 if cherry else (0.31 if pine else -1.46)
    # Mark two old branch collars on opposite sides, by column, ring and size.
    cuts = {
        "fir": [(13, 4, 0.98), (34, 5, 0.79)],
        "pear_tree": [(7, 5, 0.87), (29, 6, 1.08)],
        "cherry_tree": [(15, 7, 0.82), (32, 9, 0.58)],
    }[species]
    verts, faces, colors = [], [], []
    grid, surface = {}, {}
    for j, (y, core, flare, dx, dz) in enumerate(rings):
        for i in range(SIDES):
            a = i * T / SIDES
            turn = a + 0.097 * sin(6 * y + 2 * a) + 0.043 * sin(3 * y - a)
            root = 0.5 + 0.5 * cos(5 * turn + 0.53 * sin(2 * a) + 0.38 * cos(3 * a) + phase)
            ridge = root**2.1 * (0.96 + 0.14 * cos(a * 3) + 0.11 * sin(a * 2))
            grain = 0.5 + 0.5 * sin(a * 11 + 0.77 * sin(3 * a) + 0.58 * sin(8 * y + a * 5) + phase)
            radius = core * (0.992 + 0.027 * cos(a * 4) + 0.041 * grain) + flare * ridge
            surface[i, j] = V((dx * lean + radius * cos(turn), y, dz * lean + 0.96 * radius * sin(turn)))
            if any(abs(i - mid) < 3 and base < j < base + 3 for mid, base, _ in cuts):
                continue
            grid[i, j] = len(verts)
            verts.append(surface[i, j])
            value = 0.21 + 0.43 * grain + 0.30 * root + 0.085 * sin(a * 6 + y * 2.7)
            foot = min(1., 0.38 + 2.72 * y + 0.17 * ridge)
            shadow = max(0.57, 1. - max(y - (0.44 if pine else 0.76), 0.) * 0.66)
            colors.append(tint(lerp(dark, light, value), foot * shadow))
    # Cherry trunks have short horizontal lenticels. Evergreen and pear bark
    # splits lengthways along the roots. Leave clear space around each scar.
    marked = set()
    if cherry:
        strokes = [(i, j, 3 + (i + j) % 4) for j in range(4, 12) for i in range((j * 7) % 12, SIDES, 12)]
    else:
        strokes = [(i, 1 + i * 5 % 6, 2 + i % 4) for i in range(SIDES) if i % 7 in (0, 2, 5)]
    for col, row, length in strokes:
        edge = [((col + k) % SIDES, row) if cherry else (col, row + k) for k in range(length + 1)]
        other = [(i, j + 1) if cherry else ((i + 1) % SIDES, j) for i, j in edge]
        if all(p in grid for p in edge + other):
            _grain(verts, faces, colors, [(grid[a], grid[b]) for a, b in zip(edge, other)], cherry)
            marked.update(edge[:-1])
    for j in range(len(rings) - 1):
        for i in range(SIDES):
            if (i, j) in marked:
                continue
            if any(mid - 3 <= i < mid + 3 and base <= j < base + 3 for mid, base, _ in cuts):
                continue
            k = (i + 1) % SIDES
            faces.append((grid[i, j], grid[k, j], grid[k, j + 1], grid[i, j + 1]))
    for j in (0, len(rings) - 1):
        cap = [grid[i, j] for i in range(SIDES)]
        center = len(verts)
        verts.append(sum((verts[i] for i in cap), V()) / SIDES)
        colors.append(dark)
        for i in range(SIDES):
            faces.append((cap[i - 1], cap[i], center))
    for mid, base, size in cuts:
        _knot(verts, faces, colors, grid, surface, mid, base, size)
    solid(verts, faces, colors, BARK, smooth=True)
    if not pine and not cherry:
        for angle in (0.2, 2.51, 4.4):
            axis = V((cos(angle), 0, sin(angle)))
            path([V((0, 0.86, 0)), axis * 0.15 + V((0, 1.12, 0)), axis * 0.49 + V((0, 1.46, 0))],
                 [0.115, 0.121, 0.067], ["A65C32", "BD753E", "90512B"], BARK, n=9)


def wind(falling_petals=None):
    """Bake one continuous bend field across boughs, fruit, stems and tips."""
    for verts, _, _, tags, weights in batches.values():
        for i, p in enumerate(verts):
            # Detached cherry petals use the same channel as a birth time.
            if p.y < 0.36 or tags[i] == falling_petals:
                continue
            span = hypot(p.x, p.z)
            stem = max(0., (p.y - 0.36) * 0.30)
            tip = max(0., span - 0.23) ** 1.6
            weights[i] = min(1.17, stem + tip * (0.53 + 0.093 * sin(p.x * 5.7 + p.z * 3.1)))

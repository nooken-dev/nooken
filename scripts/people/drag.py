"""Model-space contacts for the Red Cap courier's departure."""
import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def swing(start, end):
    v = unit(end)
    return Rotation.from_quat(np.column_stack((np.cross(start, v), 1. + v @ start)))


def blend(a, b, weight):
    return a * Rotation.from_rotvec((a.inv() * b).as_rotvec() * weight[:, None])


def curve(t, points):
    return PchipInterpolator(*zip(*points))(np.clip(t, points[0][0], points[-1][0]))


def bow_legs(game, mesh):
    """Give the stretched section between the shorts and socks a moving arc.

    The knee joint is pulled close to the shoe on this take. Bend the
    intervening skin rings without translating either clothing seam.
    """
    part, = mesh["primitives"]
    vertices = game.field(part["attributes"]["POSITION"]).copy()
    normals = game.field(part["attributes"]["NORMAL"]).copy()
    x, y, _ = vertices.T
    u = np.clip((.349 - y) / (.349 - .216), 0., 1.)
    arc = -.083 * np.sin(np.pi * u) - .069 * np.sin(2. * np.pi * u)
    # Slope in the extended pose, where the blended knee spans about 1.1 m.
    slope = (.083 * np.pi * np.cos(np.pi * u) + .138 * np.pi * np.cos(2. * np.pi * u)) / 1.1
    for side, sign in (("L", 1.), ("R", -1.)):
        inside = (x * sign > 0.) & (u > .001) & (u < .999)
        offset = np.zeros_like(vertices)
        offset[inside, 2] = arc[inside]
        tilted = normals.copy()
        tilted[inside, 1] -= slope[inside] * normals[inside, 2]
        part["targets"].append(dict(POSITION=game.add(offset, "VEC3", True),
                                    NORMAL=game.add(unit(tilted) - normals, "VEC3")))
        mesh["weights"].append(0.)
        mesh["extras"]["targetNames"].append("Pull." + side)


def scramble(game, clip, rest, clock, t, center, ramp, pulse, keyframes, continuous):
    """Reach in the departure floor plane. Only the rendered skeleton deforms."""
    nodes = game.doc["nodes"]
    indices = {n["name"].removeprefix("Red_"): i for i, n in enumerate(nodes) if n["name"].startswith("Red_")}
    tracks = {(c["target"]["node"], c["target"]["path"]): clip["samplers"][c["sampler"]]["output"]
              for c in clip["channels"]}

    def bind(name):
        return np.array(nodes[indices[name]]["translation"])

    def put(name, kind, values, amount):
        i = indices[name]
        target = tracks.get((i, kind))
        if target is None:
            default = np.tile(nodes[i][kind], (len(t), 1))
        else:
            default = game.field(target).copy()
        if kind == "rotation":
            result = blend(Rotation.from_quat(default), values, amount)
            data = continuous(result.as_quat())
        else:
            result = data = default + (values - default) * amount[:, None]
        if target is None:
            keyframes(game, clip, clock, i, kind, data)
        else:
            game.field(target)[:] = data
        return result

    # Drop on the hands, then let the hips roll up as the heels are caught.
    flat = ramp(.014, .138)
    back = pulse(.217, .297, .417)
    effort = pulse(.132, .164, .196) - pulse(.196, .226, .253)
    up = unit(np.column_stack((-np.ones_like(t), -.12 - .42 * back + .045 * effort, .25 + .035 * effort)))
    across = unit(np.cross(up, [0., -.96, .076]))
    prone = Rotation.from_matrix(np.stack((across, up, np.cross(across, up)), axis=-1))
    roll = blend(Rotation.identity(), prone, flat)
    # Align once with the tunnel. Do not wind back through the takeoff pose.
    crossing = np.searchsorted(t, .5)
    transit = Rotation.from_quat(game.field(tracks[indices["Hips"], "rotation"])[crossing - 1])
    roll = blend(roll, transit, ramp(.326, .439))
    hip = put("Hips", "rotation", roll, t < .5)

    # Head lifts independently from the chest. Split the turn down the neck.
    glance = pulse(.021, .074, .126) + pulse(.161, .263, .331)
    yaw = .05 + .31 * glance - .28 * pulse(.123, .15, .195) - .14 * ramp(.317, .393)
    tilt = .71 * flat + .095 * effort + .59 * ramp(.304, .467)
    nod = -.235 * flat + .21 * pulse(.084, .13, .161) - .065 * glance
    look = Rotation.from_euler("YZX", np.column_stack((yaw, tilt, nod)))
    turn = (hip.inv() * look).as_rotvec()
    for name, share in (("Neck", .61), ("Head", .39)):
        put(name, "rotation", Rotation.from_rotvec(turn * share), ramp(0., .034) * (1. - ramp(.451, .522)))

    lift_head = ramp(.018, .119) * (1. - ramp(.344, .436))
    raised = hip.inv().apply([-.048, .072, .091])
    clearance = .03 * pulse(.356, .452, .521) + .027 * pulse(.508, .588, .673)
    neck = bind("Neck") + raised * lift_head[:, None] + clearance[:, None] * [0., 1., 0.]
    put("Neck", "translation", neck, np.ones_like(t))

    # Increase the distance between ribs and pelvis. This keeps the head,
    # shoulder sockets and sleeve rims rigid while the shirt pulls taut.
    # Lengthen between joints to avoid shearing the skull as he turns.
    extra = .26 * pulse(.189, .322, .437) + .093 * pulse(.552, .619, .692)
    ribs = bind("Chest") + extra[:, None] * [0., 1., 0.]
    put("Chest", "translation", ribs, np.ones_like(t))
    for side, sign in (("L", 1.), ("R", -1.)):
        near = sign > 0
        thigh, shin = (name + "_" + side for name in ("Thigh", "Shin"))
        delay = -.009 * sign
        tug = pulse(.104 + delay, .271 + delay, .473)
        # Aim the legs up the funnel. Lengthen between the cuff and sock
        # so the short legs can trail well beyond their usual reach.
        toe = curve(t - delay, [
            (0., [.1 * sign, .111, 0.]), (.032, [.09 * sign, .112, .025]),
            (.098, [.34, .3 + .048 * sign, .16 * sign]),
            (.168, [.79, .57 - .117 * sign, .14 * sign]),
            (.25, [1.346, 1.068 - .124 * sign, .105 * sign]),
            (.323, [1.48, 1.285 - .077 * sign, .088 * sign]),
            (.39, [1.68, 1.69 + .108 * sign, -.052 + .096 * sign])])
        if not near:
            # Leave room for the arc of the planted heel between baked keys.
            toe[:, 1] = curve(t, [(0., .1117), (.041, .112), (.055, .115), (.069, .1218),
                                  (.082, .1205), (.096, .129), (.117, .215), (.177, .687),
                                  (.259, 1.192), (.332, 1.362), (.399, 1.582)])
        to_ankle = hip.inv().apply(toe - center) - bind(thigh)
        leg = swing(rest[indices[thigh]].apply([0., 1., 0.]), to_ankle) * rest[indices[thigh]]
        hold = ramp(.0, .013) * (1. - ramp(.388, .468))
        put(thigh, "rotation", leg, hold)
        put(shin, "rotation", Rotation.identity(), hold)
        shoe = "Foot_" + side
        # The grounded sole peels away before the toes point into the eye.
        sole = (hip * leg).inv() * rest[indices[shoe]]
        point = Rotation.from_euler("x", 1.04 + .16 * sign) * rest[indices[shoe]]
        toe_roll = rest[indices[thigh]].inv() * point
        put(shoe, "rotation", blend(sole, toe_roll, ramp(.067 if near else .089, .176)), hold)
        taper = game.field(tracks[indices[shin], "scale"]).copy()
        taper[:, (0, 2)] *= (1. - .43 * tug[:, None])
        taper[:, 1] *= 1. - .39 * tug
        put(shin, "scale", taper, np.ones_like(t))
        length = np.linalg.norm(to_ankle, axis=1)
        a = game.field(tracks[indices[thigh], "scale"])[:, 1].copy()
        b = game.field(tracks[indices[shin], "scale"])[:, 1].copy()
        knee = np.maximum(.10, length / a - b * bind("Foot_" + side)[1])
        put(shin, "translation", knee[:, None] * [0., 1., 0.], hold)

        # Each hand catches, reaches again while the other bears weight,
        # then breaks free. A locked palm is stationary in floor space.
        clav, arm, fore, hand = (name + "_" + side for name in ("Clavicle", "Upper_arm", "Forearm", "Hand"))
        lift = pulse(.146, .177, .201) if near else pulse(.209, .231, .257)
        reach = ramp(.159, .20) if near else ramp(.214, .256)
        slip = ramp(.247, .348) if near else ramp(.287, .371)
        x = (-.218 if near else -.751) - (.298 if near else .192) * reach + .35 * slip
        z = (.51 if near else -.024) + .043 * lift
        y = .073 + .134 * lift + (.29 if near else .21) * slip**2 + .072 * (1. - ramp(.083, .129))
        wrist = np.column_stack((x, y, z))
        weight = ramp(.019, .12 if near else .132) * (1. - ramp(.526, .641 if near else .677))
        release = ramp(.309 if near else .329, .385 if near else .406)[:, None]
        collar = put(clav, "rotation", rest[indices[clav]], weight)
        shoulder = bind("Spine") + ribs + bind(clav) + collar.apply(bind(arm))
        path = hip.inv().apply(wrist - center) - shoulder
        # Carry the reach into the tunnel. One hand claws toward camera
        # while the other trails his shoulder until the exit.
        grasp = pulse(.335, .411, .553)
        outward_reach = np.column_stack((sign * (.265 + .052 * grasp),
                                         (.076 if near else .213) + .11 * grasp,
                                         (.214 if near else .055) + .135 * grasp))
        path = (1. - release) * path + release * outward_reach
        axis = unit(path)
        pole = hip.inv().apply([.38, .16, sign])
        outward = unit(pole - (axis * pole).sum(1)[:, None] * axis)
        elbow = .542 * path + outward * (.082 + .068 * lift - .067 * slip)[:, None]
        elbow = (1. - release) * elbow + release * (.51 * path + [.049*sign, -.088, -.023])
        upper = swing(rest[indices[arm]].apply([0., 1., 0.]), elbow) * rest[indices[arm]]
        lower = upper * swing(np.array([0., 1., 0.]), upper.inv().apply(path - elbow))
        put(arm, "rotation", collar.inv() * upper, weight)
        put(fore, "rotation", upper.inv() * lower, weight)
        for name, bone in ((fore, elbow), (hand, path - elbow)):
            put(name, "translation", np.linalg.norm(bone, axis=1)[:, None] * [0., 1., 0.], weight)
        fingers = unit(np.column_stack((-.72 - .16 * reach, -.08 - .29 * lift, .65 + .16 * reach)))
        thumb = unit(np.cross([0., -sign, 0.], fingers))
        palm = Rotation.from_matrix(np.stack((np.cross(fingers, thumb), fingers, thumb), axis=-1))
        grip = swing(rest[indices[hand]].apply([0., 1., 0.]), path - elbow) * rest[indices[hand]]
        put(hand, "rotation", blend((hip * lower).inv() * palm, grip, release[:, 0]), weight)
        put(hand, "scale", 1.22, weight)
        # Fan the fingertips and curl them under in the recovery stroke.
        for digit, spread in (("Index", .18), ("Middle", 0.), ("Pinky", -.225), ("Thumb", .23)):
            base = digit + "_1_" + side
            opened = Rotation.from_euler("x", spread * (1. - lift[:, None]))
            curl = Rotation.from_euler("z", sign * (.18 - .44 * lift[:, None]))
            local = rest[indices[hand]].inv() * rest[indices[base]]
            put(base, "rotation", opened * curl * local, weight)

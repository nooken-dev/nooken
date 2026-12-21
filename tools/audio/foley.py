"""Hand-animated, diegetic interactions and footsteps, synthesized offline."""

from synth import RATE, TWOPI, air, clock, curve, encode, hz, mallet
from synth import np, play, room, shape, stereo, sweep, wood


def rustle(rng, seconds, lo, hi, attack=0.019, release=0.04, density=0.68):
    t = clock(seconds)
    fast = np.interp(
        t,
        np.linspace(0, seconds, round(117 * seconds) + 2),
        rng.uniform(0.1, 1.0, round(117 * seconds) + 2),
    )
    return air(rng, t, lo, hi) * shape(t, attack, release) * (1.0 - density + density * fast)


def grain(rng, mix, at, duration, count, gain, lo=1450, hi=6500):
    for _ in range(count):
        t = clock(rng.uniform(0.003, 0.018))
        x = air(rng, t, lo, hi) * shape(t, 0.001, 0.003) * np.exp(-t / 0.006)
        play(mix, x, at + rng.random() * duration, gain * rng.uniform(0.22, 1.0), rng.uniform(-0.58, 0.58))


def steps():
    for surface_idx, surface in enumerate(["grass", "sand", "wood", "stone", "water"]):
        for index in range(3):
            rng = np.random.default_rng(802 + index + surface_idx * 97)
            mix = stereo(0.32)
            tap = rng.uniform(0.049, 0.073)
            root = rng.uniform(69.0, 99.0)
            # Initial heel impact and a smaller roll forward over the toe.
            play(mix, sweep(144, root, 0.134, 0.042, harmonics=(1.0, 0.22)), 0.0, 0.79)
            play(mix, sweep(157, root * 1.19, 0.145, 0.038, harmonics=(1.0, 0.21)), tap, 0.42)
            play(mix, rustle(rng, 0.126, 197, 928, 0.008, 0.094), 0.0, 0.376)
            if surface == "grass":
                play(mix, rustle(rng, 0.167, 1080, 4230, 0.018, 0.102), 0.0, 0.249)
                play(mix, rustle(rng, 0.114, 2180, 6380, 0.017, 0.086), tap, 0.087)
                grain(rng, mix, 0.014, 0.084, 17, 0.171, 1570, 4650)
            elif surface == "sand":
                play(mix, rustle(rng, 0.213, 650, 2970, 0.026, 0.141), 0.0, 0.267)
                play(mix, rustle(rng, 0.182, 3200, 5520, 0.058, 0.11), 0.012, 0.069)
                grain(rng, mix, 0.005, 0.126, 45, 0.122, 1179, 4590)
            elif surface == "water":
                # The shallow impact is followed by individual pitched droplets.
                play(mix, rustle(rng, 0.19, 388, 1840, 0.011, 0.139), 0.01, 0.45)
                play(mix, rustle(rng, 0.18, 1820, 6200, 0.022, 0.129), tap * 0.45, 0.112)
                for drop in range(15):
                    start = rng.uniform(0.037, 0.232)
                    pitch = rng.uniform(390, 1980) * (1.0 + start)
                    bubble = sweep(pitch, pitch * rng.uniform(1.1, 1.71), 0.06, 0.011)
                    play(mix, bubble, start, rng.uniform(0.04, 0.16), rng.uniform(-0.58, 0.58))
                grain(rng, mix, 0.012, 0.119, 36, 0.125, 1510, 7200)
            elif surface == "wood":
                play(mix, wood(rng, rng.uniform(168, 190), 0.237, 0.066), 0.011, 0.72)
                play(mix, wood(rng, rng.uniform(381, 458), 0.103, 0.023), tap, 0.185)
                play(mix, rustle(rng, 0.109, 854, 2100, 0.021, 0.076), tap, 0.084)
            else:
                play(mix, wood(rng, rng.uniform(341, 409), 0.138, 0.026), 0.004, 0.555)
                play(mix, wood(rng, rng.uniform(817, 907), 0.124, 0.019), tap, 0.154)
                play(mix, rustle(rng, 0.143, 800, 5378, 0.021, 0.107), 0.029, 0.179)
                grain(rng, mix, 0.023, 0.061, 7, 0.115, 760, 2157)
            mix = room(rng, mix, 0.077, 0.127)
            encode(f"step/{surface}{index}", mix, -35.0, ceiling=7600, limit=-12.0)


def doorstep():
    """Two knuckles on a hollow timber door, followed by a descending bell."""
    rng = np.random.default_rng(2214)
    knocks = stereo(0.54)
    for at, hit, strength in [(0.0, 199, 0.87), (0.205, 216, 1.0)]:
        play(knocks, wood(rng, hit, 0.189, 0.039), at, strength)
        play(knocks, wood(rng, 532, 0.091, 0.016), at, 0.43 * strength)
        play(knocks, sweep(136, 93, 0.19, 0.064), at + 0.003, 0.66 * strength)
        play(knocks, rustle(rng, 0.103, 310, 1930, 0.003, 0.089), at, 0.26)
    encode("fx/knock", room(rng, knocks, 0.16, 0.19), -25.5, ceiling=4700, limit=-6.0)
    bell = stereo(1.38)
    for at, note, pan in [(0.0, 78, -0.12), (0.316, 74, 0.12)]:
        play(bell, mallet(rng, hz(note), 1.0, 0.235, 0.67), at, 0.65, pan)
        play(bell, mallet(rng, 2.004 * hz(note), 0.61, 0.16), at, 0.093, -pan)
    encode("fx/doorbell", room(rng, bell, 0.13, 0.32), -28.0, ceiling=6800, limit=-7.0)


def events():
    doorstep()
    rng = np.random.default_rng(127)

    def finish(name, mix, target=-26.0, wet=0.108, high=9000):
        encode(
            f"fx/{name}", room(rng, mix, wet, min(0.465, len(mix) / RATE)), target, ceiling=high, limit=-7.0
        )

    click = stereo(0.124)
    play(click, wood(rng, 874, 0.096, 0.017), 0.0, 0.54)
    play(click, sweep(749, 563, 0.08, 0.017), 0.01, 0.26)
    play(click, rustle(rng, 0.061, 936, 3548, 0.003, 0.046), 0.002, 0.061)
    finish("click", click, -34.0, 0.042, 6250)

    build = stereo(0.816)
    play(build, rustle(rng, 0.169, 468, 2275, 0.061, 0.098), 0.0, 0.086, -0.21)
    play(build, wood(rng, 237, 0.23, 0.056), 0.044, 0.68)
    play(build, sweep(171, 62, 0.177, 0.054, harmonics=(1.0, 0.336)), 0.043, 1.0)
    play(build, wood(rng, 525, 0.156, 0.037), 0.089, 0.36, 0.13)
    grain(rng, build, 0.086, 0.133, 17, 0.064)
    for i, note in enumerate((74, 81)):
        play(
            build,
            mallet(rng, hz(note), 0.472, 0.113, 0.47),
            0.16 + 0.073 * i,
            0.23 - 0.035 * i,
            (-0.21, 0.21)[i],
        )
    finish("build", build, -26.5, 0.149)

    pickup = stereo(0.487)
    play(pickup, sweep(212, 476, 0.152, 0.069, harmonics=(1.0, 0.21, 0.05)), 0.0, 0.93)
    play(pickup, wood(rng, 544, 0.084, 0.024), 0.002, 0.339)
    play(pickup, mallet(rng, hz(81), 0.33, 0.096, 0.45), 0.069, 0.245, 0.185)
    play(pickup, rustle(rng, 0.138, 413, 1490, 0.026, 0.092), 0.0, 0.174, -0.14)
    finish("pickup", pickup, -28.0)

    drop = stereo(0.367)
    play(drop, sweep(331, 115, 0.221, 0.069, harmonics=(1.0, 0.241)), 0.0, 0.871)
    play(drop, wood(rng, 281, 0.187, 0.05), 0.0, 0.831)
    play(drop, wood(rng, 388, 0.12, 0.033), 0.057, 0.346)
    play(drop, rustle(rng, 0.144, 378, 2095, 0.013, 0.112), 0.026, 0.105)
    finish("drop", drop, -28.0)

    for opening in (True, False):
        case = stereo(0.413)
        play(case, wood(rng, 572 if opening else 370, 0.129, 0.035), 0.0, 0.39)
        play(case, rustle(rng, 0.228, 390, 1680, 0.054, 0.149), 0.0, 0.119, 0.061)
        play(
            case,
            sweep(
                249 if opening else 511,
                577 if opening else 234,
                0.238,
                0.094,
                attack=0.018,
                harmonics=(1.0, 0.183, 0.065),
            ),
            0.008,
            0.381,
        )
        play(case, wood(rng, 678 if opening else 265, 0.118, 0.029), 0.123, 0.205, 0.119)
        finish("open" if opening else "close", case, -30.0)

    paper = stereo(0.476)
    play(paper, rustle(rng, 0.264, 697, 2514, 0.115, 0.139), 0.0, 0.214, -0.242)
    play(paper, rustle(rng, 0.18, 2101, 4884, 0.092, 0.079), 0.041, 0.116, 0.314)
    play(paper, rustle(rng, 0.096, 714, 2562, 0.007, 0.078), 0.197, 0.312, 0.116)
    play(paper, wood(rng, 357, 0.119, 0.034), 0.209, 0.167)
    grain(rng, paper, 0.013, 0.18, 42, 0.083)
    finish("page", paper, -31.5, 0.078, 6587)

    # A wooden latch, two dry knocks and the quiet pitch wobble of a hinge.
    door = stereo(0.89)
    play(door, wood(rng, 375, 0.139, 0.029), 0.0, 0.561, -0.131)
    play(door, wood(rng, 142, 0.391, 0.098), 0.043, 0.645)
    play(door, rustle(rng, 0.28, 263, 1360, 0.034, 0.183), 0.032, 0.169)
    t = clock(0.402)
    f = curve(t, (0.0, 356), (0.046, 419), (0.221, 374), (0.29, 402), (0.4, 418)) + 5.0 * np.sin(42 * t)
    squeak = (
        np.sin(TWOPI * np.cumsum(f) / RATE)
        * shape(t, 0.083, 0.204)
        * (0.43 + 0.23 * np.sin(96 * t) + 0.14 * air(rng, t, 85, 442))
    )
    play(door, squeak, 0.105, 0.135, 0.084)
    play(door, wood(rng, 209, 0.267, 0.062), 0.455, 0.376, 0.164)
    finish("door", door, -27.0, 0.156, 6500)

    # A compact leaf shutter with a sprung return and a felt stop.
    shutter = stereo(0.398)
    for i, (at, f, amp, pan) in enumerate(
        (
            (0.0, 783, 0.39, -0.19),
            (0.01, 1282, 0.22, -0.16),
            (0.069, 337, 0.811, 0.16),
            (0.079, 1248, 0.264, 0.175),
            (0.137, 767, 0.132, 0.026),
        )
    ):
        play(shutter, wood(rng, f, 0.085, 0.012), at, amp, pan)
        play(shutter, rustle(rng, 0.053, 1168, 7394, 0.001, 0.051), at, 0.73 * amp, pan)
    play(shutter, sweep(731, 1179, 0.075, 0.029), 0.003, 0.137)
    finish("camera", shutter, -28.5, 0.135)

    for name, target, score in (
        (
            "success",
            -25.0,
            [(0.0, 74, 0.62), (0.084, 78, 0.52), (0.156, 81, 0.46), (0.248, 83, 0.44), (0.255, 86, 0.18)],
        ),
        ("notification", -26.0, [(0.0, 78, 0.58), (0.111, 83, 0.607), (0.113, 90, 0.089)]),
        ("error", -28.0, [(0.0, 65, 0.61), (0.123, 62, 0.604)]),
    ):
        mix = stereo(0.98 if name == "success" else 0.813)
        for i, (at, note, amp) in enumerate(score):
            x = mallet(
                rng,
                hz(note),
                0.64,
                0.123 if name == "error" else 0.183,
                0.323 if name == "error" else 0.733,
            )
            play(mix, x, at, amp, (-0.152, 0.152)[i % 2])
        play(mix, wood(rng, 313, 0.171, 0.035), 0.0, 0.19)
        finish(name, mix, target, 0.185, 7000)

    chime = stereo(0.82)
    for at, note, gain, pan in ((0.0, 79, 0.54, -0.16), (0.092, 86, 0.48, 0.14), (0.19, 91, 0.35, 0.0)):
        play(chime, mallet(rng, hz(note), 0.54, 0.15, 0.76), at, gain, pan)
    finish("star_chime", chime, -27.5, 0.135, 8100)


if __name__ == "__main__":
    events()
    steps()

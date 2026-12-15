"""Cyclic wind and breaking water, together with independent animal calls."""

from synth import RATE, TWOPI, air, clock, curve, encode, np, play, room, shape, stereo


def breeze(rng, x, t, strength, band, spread=0.62):
    shared = air(rng, t, *band, loop=True)
    for ch in (0, 1):
        side = air(rng, t, *band, loop=True)
        x[:, ch] += strength * ((1.0 - spread) * shared + spread * side)


def coast():
    rng = np.random.default_rng(128)
    duration = 31.68
    x = stereo(duration)
    t = clock(duration)
    a = t * TWOPI / duration
    # Constant far-away surf; the lower band remains directionally coherent.
    breeze(rng, x, t, 0.256 + 0.041 * np.sin(5 * a) + 0.032 * np.cos(11 * a), (64, 168), 0.26)
    breeze(rng, x, t, 0.151 + 0.041 * np.cos(7 * a) + 0.018 * np.sin(16 * a + 0.466), (161, 586), 0.45)
    breeze(rng, x, t, 0.029 + 0.009 * np.cos(6 * a), (732, 3321))
    # Each incoming wave first rumbles, then curls independently left and
    # right, dispersing in a wider, higher band as the swash reaches the sand.
    for i, at in enumerate((-0.7, 4.09, 8.56, 12.37, 17.68, 22.79, 26.54)):
        span = rng.uniform(5.4, 7.55)
        t = clock(span)
        u = t / span
        f = rng.uniform(0.36, 0.56)
        swell = curve(
            u, (0, 0), (0.097, 0.13), (0.313, 0.87), (f, 1.0), (0.647, 0.42), (0.885, 0.068), (1.0, 0)
        )
        foam = curve(
            u,
            (0, 0),
            (f - 0.131, 0.071),
            (f - 0.067, 0.552),
            (f, 0.99),
            (f + 0.05, 0.94),
            (0.805, 0.39),
            (0.912, 0.08),
            (1.0, 0.0),
        )
        drift = 0.69 + 0.31 * rng.random()
        play(x, swell * air(rng, t, 64, 213), at, 0.392 * drift, rng.uniform(-0.32, 0.32), True)
        play(x, foam * air(rng, t, 276, 1796), at, 0.216 * drift, rng.uniform(-0.33, 0.33), True)
        for sign in [-1, 1]:
            move = sign * rng.uniform(0.035, 0.218)
            foam_flicker = 1.0 + 0.113 * air(rng, t, 4, 11) + 0.043 * air(rng, t, 18, 27)
            play(
                x, foam * foam_flicker * air(rng, t, 382, 2304), at + move, 0.119 * drift, sign * 0.88, True
            )
            play(
                x, foam**1.39 * air(rng, t, 1740, 5934), at + move + 0.114, 0.048 * drift, sign * 0.81, True
            )
        for _ in range(96):
            sec = rng.uniform(0.011, 0.054)
            g = clock(sec)
            rise = rng.uniform(286, 722)
            pitch = rng.uniform(612.0, 3274)
            xform = np.sin(TWOPI * (pitch * g + 0.5 * rise / sec * g**2)) * shape(g, 0.003, 0.011)
            play(
                x,
                xform,
                at + span * (f + rng.uniform(0.076, 0.337)),
                rng.uniform(0.003, 0.029),
                rng.uniform(-0.94, 0.94),
                True,
            )
    encode("shore", x, -29.0, loop=True, ceiling=8100)


def meadow():
    rng = np.random.default_rng(291)
    span = 23.47
    x = stereo(span)
    t = clock(span)
    a = t * TWOPI / span
    gust = 0.276 + 0.087 * np.sin(3 * a) + 0.044 * np.cos(7 * a) + 0.028 * np.sin(15 * a)
    breeze(rng, x, t, gust, (91, 392), 0.45)
    breeze(rng, x, t, gust * 0.217, (423, 1328))
    breeze(rng, x, t, gust * 0.109, (1730, 4520))
    for i in range(39):
        at = rng.uniform(0.0, span)
        side = rng.uniform(-1.0, 1.0)
        t = clock(rng.uniform(0.371, 1.825))
        rustle = air(rng, t, 882, 2890) * (0.791 + 0.159 * air(rng, t, 9, 16))
        play(x, rustle * shape(t, t[-1] * 0.441, t[-1] * 0.551), at, rng.uniform(0.009, 0.072), side, True)
    encode("meadow", x, -37.5, loop=True, ceiling=6630)


def night():
    rng = np.random.default_rng(3544)
    span = 29.32
    x = stereo(span)
    t = clock(span)
    a = t * TWOPI / span
    breeze(rng, x, t, 0.146 + 0.025 * np.sin(5 * a), (162, 627))
    breeze(rng, x, t, 0.029 + 0.012 * np.sin(7 * a), (1211, 3463))
    # Soft sets of three ticks, with independent tempos on either side of the listener.
    for sign in [-1, 1]:
        at = 0.117
        f = 3600 + rng.uniform(-232.0, 232.0)
        while at < span:
            pan = sign * rng.uniform(0.274, 0.831)
            amp = rng.uniform(0.023, 0.105)
            for j in range(rng.integers(2, 5)):
                t = clock(rng.uniform(0.036, 0.042))
                phase = TWOPI * ((0.94 * f + rng.uniform(-51, 52)) * t + 1914.0 * t * t)
                rasp = (np.sin(phase) * 0.86 + 0.173 * air(rng, t, 2691, 4067)) * shape(t, 0.012, 0.023)
                play(x, rasp, at + j * 0.058, amp, pan, True)
            at += rng.uniform(0.328, 1.674)
    for start in (5.2, 18.96):
        # A soft, two-note call across the bay.
        for i, f in enumerate((629.0, 493.0)):
            t = clock(0.278)
            phase = TWOPI * ((f + 13) * t - 53 * t * t)
            call = (np.sin(phase) + 0.36 * np.sin(phase * 2)) * shape(t, 0.079, 0.149)
            play(x, call, start + 0.231 * i, 0.055, -0.628, True)
    encode("night", room(rng, x, 0.141, 0.668, True), -39.0, loop=True, ceiling=4900)


BIRDS = [
    [
        (0.0, 0.22, [(0.0, 2196), (0.18, 2539), (0.49, 2432), (0.92, 3018), (1.0, 2776)]),
        (0.235, 0.074, [(0.0, 2484), (0.61, 2109), (1.0, 1906)]),
        (0.402, 0.133, [(0.0, 2140), (0.63, 2944), (1.0, 2778)]),
    ],
    [
        (0.0, 0.153, [(0.0, 1688), (0.26, 2095), (0.47, 1924), (0.89, 1737), (1.0, 2117)]),
        (0.221, 0.226, [(0.0, 1855), (0.47, 1756), (0.58, 2246), (0.88, 2014), (1.0, 1920)]),
        (0.684, 0.137, [(0.0, 1842), (0.44, 1474), (0.54, 1739), (1.0, 1872)]),
    ],
    [
        (0.0, 0.415, [(0.0, 824), (0.194, 1172), (0.41, 1081), (0.66, 908), (0.864, 854), (1.0, 683)]),
        (0.51, 0.25, [(0.0, 724), (0.274, 1053), (0.61, 922), (1.0, 695)]),
    ],
    [
        (0.0, 0.137, [(0.0, 2316), (0.195, 2116), (0.827, 2938), (1.0, 2613)]),
        (0.177, 0.09, [(0.0, 2028), (0.61, 2321), (1.0, 2119)]),
        (0.328, 0.118, [(0.0, 2577), (0.516, 2457), (1.0, 1917)]),
        (0.489, 0.097, [(0.0, 2307), (0.28, 2487), (0.47, 2231), (0.67, 2363), (1.0, 2131)]),
    ],
]


def birds():
    rng = np.random.default_rng(181)
    for index, score in enumerate(BIRDS):
        x = stereo(1.432)
        pan = [-0.426, 0.386, -0.539, 0.675][index]
        for at, span, contour in score:
            t = clock(span)
            f = curve(t / span, *contour)
            f += np.sin(t * TWOPI * 36) * 12 + air(rng, t, 60, 143) * 6
            phase = TWOPI * np.cumsum(f) / RATE
            y = np.sin(phase) + (0.34 if index == 2 else 0.153) * np.sin(phase * 2)
            y += 0.079 * air(rng, t, min(f) * 0.8, max(f) * 1.13)
            y *= shape(t, span * 0.213, span * 0.438)
            play(x, y, at, rng.uniform(0.719, 1.0), pan)
            play(x, y, at + 0.094, 0.108, -pan)
        encode(f"fx/bird{index}", room(rng, x, 0.297, 0.636), -34.7, ceiling=5460)


if __name__ == "__main__":
    coast()
    meadow()
    night()
    birds()

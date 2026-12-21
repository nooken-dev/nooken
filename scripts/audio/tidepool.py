"""Tidepool, an original 32-bar island record in D at 96 BPM.

The first eight bars introduce a lifted fourth-to-sixth motif. A second,
syncopated answer leads to a quieter bridge and a returning final phrase.
All the instruments and the room are synthesized. No samples are used.
"""

from synth import RATE, TWOPI, air, clock, encode, filter_audio, hz, np, play, room, shape, stereo, wood

BEAT = 60 / 96
# Bass note, alternate bass note, and voicing for the four plucked strings.
CHORDS = {
    "D69": (38, 45, (54, 59, 64, 69)),
    "D9": (38, 45, (54, 60, 64, 69)),
    "D/F#": (42, 45, (54, 57, 62, 64)),
    "Dmaj9": (38, 45, (54, 57, 61, 64)),
    "Gmaj9": (43, 38, (54, 57, 59, 62)),
    "G6": (43, 38, (52, 57, 59, 62)),
    "Gm6": (43, 38, (52, 58, 62, 67)),
    "G/A": (33, 40, (55, 59, 62, 67)),
    "F#m": (42, 37, (52, 57, 61, 66)),
    "F#7": (42, 37, (52, 58, 61, 64)),
    "Bm9": (35, 42, (54, 57, 61, 62)),
    "B7": (35, 42, (54, 57, 63, 66)),
    "B7b9": (35, 42, (54, 57, 60, 63)),
    "E9": (40, 35, (56, 59, 62, 66)),
    "Em9": (40, 35, (55, 59, 62, 66)),
    "Em7": (40, 35, (52, 55, 59, 62)),
    "A13": (33, 40, (55, 59, 61, 66)),
    "A7": (33, 40, (55, 57, 61, 64)),
}
# Two symbols split the measure at beat three.
HARMONY = (
    "D69",
    "Gmaj9",
    "F#m",
    "B7",
    "Em9",
    "A13",
    "Dmaj9",
    "Em7 A7",
    "D69",
    "F#7",
    "Bm9",
    "D9",
    "Gmaj9",
    "Gm6",
    "D/F# B7",
    "Em9 A13",
    "Gmaj9",
    "G/A",
    "F#m",
    "Bm9",
    "Em7",
    "F#7",
    "Bm9 E9",
    "G/A A7",
    "D69",
    "Gmaj9",
    "F#m",
    "B7b9",
    "Em9",
    "A13",
    "D69",
    "Em7 A7",
)
# Lead phrases in half-beat ticks. Values are (tick, MIDI note, hold in ticks).
MELODY = (
    # A, morning
    [(1, 69, 1), (2, 74, 1.75), (5, 76, 0.75), (6, 78, 1.6)],
    [(0, 78, 2), (3, 76, 0.86), (4, 74, 1.82), (7, 71, 0.8)],
    [(0, 73, 1.8), (2, 69, 0.92), (3, 66, 1.35), (6, 69, 1.1)],
    [(0, 71, 2.4), (3, 75, 0.84), (4, 78, 1.45), (6, 75, 0.8)],
    [(0, 76, 2), (3, 71, 0.84), (4, 74, 1.48), (6, 78, 1.2)],
    [(0, 76, 1.54), (2, 73, 0.87), (3, 69, 1.92), (6, 71, 1.27)],
    [(0, 69, 1), (1, 66, 0.9), (2, 64, 0.8), (3, 66, 0.81), (4, 62, 2.67)],
    [(4, 64, 0.68), (5, 66, 0.77), (6, 69, 1.45)],
    # A2, an answering melody
    [(0, 74, 1.87), (3, 76, 0.92), (4, 78, 1.75), (6, 81, 1.4)],
    [(0, 80, 0.94), (1, 78, 1.3), (3, 76, 1.5), (5, 73, 0.79), (6, 70, 1.7)],
    [(0, 71, 0.81), (1, 74, 0.88), (2, 78, 1.82), (5, 76, 0.71), (6, 74, 0.8)],
    [(0, 72, 1.58), (2, 69, 0.85), (3, 66, 1.23), (5, 69, 0.86), (6, 64, 1.8)],
    [(0, 67, 1.1), (2, 71, 1.86), (4, 74, 1.47), (6, 81, 1.52)],
    [(0, 79, 1.78), (3, 76, 0.78), (4, 74, 1.4), (6, 70, 1.38)],
    [(0, 69, 1.36), (2, 66, 0.89), (3, 69, 0.83), (4, 71, 1.44), (6, 75, 1.51)],
    [(0, 76, 1.91), (3, 74, 0.78), (4, 73, 2.94)],
    # B, shaded part of the walk
    [(0, 71, 2.23), (3, 74, 1.02), (5, 69, 0.89), (6, 71, 1.38)],
    [(0, 67, 2.7), (4, 69, 1.53), (6, 71, 1.39)],
    [(0, 73, 1.91), (3, 69, 0.68), (4, 66, 2.21)],
    [(1, 66, 0.76), (2, 69, 0.78), (3, 71, 2.3), (6, 74, 1.25)],
    [(0, 76, 2.42), (3, 74, 1.57), (5, 71, 2.43)],
    [(0, 70, 1.64), (2, 73, 0.71), (3, 76, 1.44), (5, 78, 1.96)],
    [(0, 74, 1.6), (2, 71, 1.34), (4, 68, 1.45), (6, 71, 1.72)],
    [(0, 69, 2.12), (4, 64, 1.21), (6, 67, 1.06), (7, 69, 0.72)],
    # Return
    [(0, 74, 1.53), (2, 76, 0.83), (3, 78, 1.33), (5, 76, 0.73), (6, 74, 1.65)],
    [(0, 71, 1.79), (3, 74, 0.74), (4, 78, 1.62), (6, 81, 1.46)],
    [(0, 81, 1.71), (3, 78, 0.86), (4, 76, 1.32), (6, 73, 1.57)],
    [(0, 75, 1.93), (2, 78, 0.83), (3, 81, 1.42), (5, 78, 0.77), (6, 75, 1.61)],
    [(0, 76, 1.66), (2, 74, 0.86), (3, 71, 0.89), (4, 67, 1.24), (6, 71, 1.54)],
    [(0, 69, 1.87), (3, 66, 1.26), (5, 64, 1.14), (7, 61, 0.7)],
    [(0, 62, 3.38), (4, 66, 0.94), (5, 69, 0.82), (6, 74, 1.94)],
    [(0, 71, 0.82), (1, 67, 0.94), (2, 64, 1.58), (4, 61, 1.69)],
)


def nylon(rng, note, length, color=0.25, bass=False):
    """Damped string modes with a soft attack, pick position and tension drift."""
    t = clock(length + 0.126)
    velocity = rng.uniform(0.85, 1.11)
    f = hz(note + rng.normal(0, 0.011))
    tension = 0.007 if bass else 0.0025
    phase = TWOPI * f * (t + 0.023 * tension * (1 - np.exp(-t / 0.023)))
    pick = rng.uniform(0.214, 0.266)
    out = np.zeros_like(t)
    for n in range(1, 11):
        ratio = n * (1 + 0.000041 * n * n)
        amp = np.sin(n * np.pi * pick) / (n ** (1.29 if bass else 1.43))
        amp *= (0.74 if bass else 0.94) ** (n - 1)
        fall = (1.34 if bass else 0.533 + color * 0.443) / (1.0 + 0.42 * (n - 1) ** 1.13)
        out += amp * np.sin(ratio * phase + rng.uniform(-0.16, 0.16)) * np.exp(-t / fall)
    out += air(rng, t, 144 if bass else 560, 936 if bass else 4208) * 0.057 * np.exp(-t / 0.0082)
    return out * shape(t, 0.005 if bass else 0.0035, 0.126) * velocity


def felt(rng, note, length, flute=0.0):
    """Felt-covered wooden reeds doubled by a breathy, vibrato-free flute."""
    t = clock(length + 0.271)
    f = hz(note + rng.uniform(-0.013, 0.013))
    phase = TWOPI * f * t + 0.091 * np.sin(TWOPI * 4.37 * t) * np.minimum(1.0, t / 0.24)
    phase += 0.174 * np.exp(-t / 0.012)
    y = np.sin(phase) * np.exp(-t / 0.611)
    y += 0.239 * np.sin(2.006 * phase) * np.exp(-t / 0.269)
    y += 0.211 * np.sin(3.952 * phase) * np.exp(-t / 0.113)
    y += 0.064 * np.sin(6.26 * phase) * np.exp(-t / 0.054)
    y += air(rng, t, 574, 2369) * 0.048 * np.exp(-t / 0.014)
    if flute > 0:
        y_flute = 0.66 * np.sin(phase + 0.17) + 0.154 * np.sin(2 * phase) + 0.045 * air(rng, t, 650, 1900)
        y_flute *= shape(t, 0.061, 0.215)
        y = y * (1 - flute * 0.52) + y_flute * flute
    return y * shape(t, 0.005, 0.241)


def drums(rng):
    t = clock(0.323)
    kick = np.sin(TWOPI * (55 * t + 2.07 * (1.0 - np.exp(-t / 0.023)))) + 0.113 * air(
        rng, t, 119, 879
    ) * np.exp(-t / 0.013)
    kick *= shape(t, 0.004, 0.094) * np.exp(-t / 0.086)
    brush = air(rng, t, 650, 4900) * 0.44 + 0.41 * np.sin(TWOPI * 177 * t + 0.138)
    brush *= shape(t, 0.007, 0.126) * np.exp(-t / 0.063)
    rim = wood(rng, 477, 0.162, 0.038)
    shaker = air(rng, t, 2725, 7869) * shape(t, 0.009, 0.233) * np.exp(-t / 0.025)
    return kick, brush, rim, shaker


def compose():
    assert len(HARMONY) == len(MELODY) == 32
    rng = np.random.default_rng(202675)
    span = BEAT * len(MELODY) * 4
    trio = stereo(span)
    rhythm = stereo(span)
    tune = stereo(span)
    kick, brush, rim, shaker = drums(rng)

    def lay(bus, voice, tick, volume, pan=0.0, spread=0.008):
        # Delay the off-beat slightly, then humanize the individual player.
        at = BEAT * (bar * 4 + tick * 0.5 + 0.041 * (tick % 2)) + rng.uniform(-spread, spread)
        play(bus, voice, at, volume * rng.uniform(0.934, 1.063), pan, True)

    for bar, (symbol, phrase) in enumerate(zip(HARMONY, MELODY)):
        section = bar // 8
        bridge = section == 2
        chords = [CHORDS[n] for n in symbol.split()]
        # Bass: the half-bar change wins over the alternating fifth.
        for tick in [0, 4]:
            chord = chords[-1] if tick else chords[0]
            note = chord[1] if tick and len(chords) == 1 and bar % 4 != 3 else chord[0]
            sustain = 0.961 if tick == 0 else (0.483 if bar % 4 == 3 else 0.727)
            lay(rhythm, nylon(rng, note, sustain, bass=True), tick, 0.807 if tick == 0 else 0.63, -0.028)
        if bar % 4 == 3:
            root = CHORDS[HARMONY[(bar + 1) % 32].split()[0]][0]
            lay(rhythm, nylon(rng, root - 1, 0.22, bass=True), 7, 0.46, -0.04)

        # Fingerpicked chorus, then a softer broken-chord response on the bridge.
        if bridge:
            pattern = [(0, [0, 2]), (2, [1]), (3, [3]), (5, [0, 2]), (6, [1]), (7, [3])]
        elif bar % 2 == 0:
            pattern = [(0, [0, 1, 2]), (1, [3]), (3, [3, 2, 1]), (5, [0, 1, 2, 3]), (7, [1, 2])]
        else:
            pattern = [(0, [0, 1, 2, 3]), (2, [3, 2]), (3, [1, 2]), (4, [0]), (6, [3, 2, 1])]
        for tick, strings in pattern:
            chord = chords[-1 if tick >= 4 else 0][2]
            amplitude = (0.115 if len(strings) > 1 else 0.161) * (0.84 if bridge else 1.0)
            for j, i in enumerate(strings):
                hold = rng.uniform(0.319, 0.49) if tick % 2 == 0 else rng.uniform(0.141, 0.253)
                note = nylon(rng, chord[i], hold)
                lay(trio, note, tick + j * 0.039, amplitude, -0.366 + 0.033 * i, 0.004)
        # Right-channel answer from the second guitar. Only fill the spaces.
        if section in (1, 3) or bar % 4 == 2:
            for tick, i in [(1, 1), (4, 2), (6, 0)]:
                chord = chords[-1 if tick >= 4 else 0][2]
                tone = nylon(rng, chord[i] + 12, 0.194, 0.362)
                lay(trio, tone, tick, 0.158, 0.56)
        if bar % 8 in (3, 6, 7):
            chord = chords[-1][2]
            for j, i in enumerate((1, 2, 3)):
                lay(trio, felt(rng, chord[i] + 12, 0.173), 5 + j, 0.051, 0.383)
        # A soft brush pattern, dry rim cross-stick, and a light shaker pulse.
        weight = (0.29 if bridge else 0.417) * (0.45 if bar < 2 or bar == 31 else 1.0)
        for tick in (0, 4):
            lay(rhythm, kick, tick, weight * (1 if tick == 0 else 0.72), spread=0.003)
        if not bridge and bar % 4 in (1, 3):
            lay(rhythm, kick, 5, 0.164, 0.051)
        for tick in (2, 6):
            lay(rhythm, brush, tick, 0.224 * weight, 0.142)
            if bar > 1:
                lay(rhythm, rim, tick, 0.286 * weight, 0.241)
        for tick in range(8):
            level = (0.034 if tick % 2 else 0.014) * (0.6 if bridge else 1.0)
            lay(rhythm, shaker, tick, level, 0.446)
        if bar % 8 == 7:
            for tick in (5.5, 6.5, 7.5):
                lay(rhythm, shaker, tick, 0.022, -0.38)

        # Felt lead, nylon doubling and a mellow, sustained bridge melody.
        for j, (tick, note, length) in enumerate(phrase):
            hold = BEAT * length * 0.5
            strength = (0.312 if tick % 2 == 0 else 0.267) * (0.944 if bridge else 1.0)
            emphasis = (0.0, 0.18, 0.761, 0.33)[section]
            lay(tune, felt(rng, note, hold, emphasis), tick, strength, 0.081)
            lay(tune, nylon(rng, note, hold, 0.54), tick, 0.139, -0.148)
            if bar % 8 in [1, 4] and length > 1.3:
                lay(tune, felt(rng, note - 12, hold * 0.96), tick, 0.085, 0.315)

    rhythm = filter_audio(rhythm, 29, 8300, loop=True)
    trio = room(rng, trio, 0.134, 0.746, True)
    tune = room(rng, tune, 0.196, 1.231, True)
    tune += np.roll(tune[:, ::-1], round(0.747 * BEAT * RATE), axis=0) * 0.047
    mix = rhythm + trio + tune
    # Round only the tallest coincident attacks; leave the bass uncompressed.
    mix = 1.92 * np.tanh(mix / 1.92)
    encode("tidepool", mix, -22.5, loop=True, floor=29, ceiling=12200, limit=-4.0)


if __name__ == "__main__":
    compose()

"""Synthesize quiet seamless rain and winter wind, no sample packs required."""

import shutil
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(here.parent / "audio"))

import synth
from scipy.signal import resample_poly
from synth import RATE, TWOPI, air, clock, lufs, np, play, room, sf, shape, stereo

synth.RENDER = here.parents[1] / "target/weather/audio"
DEST = here.parents[1] / "island/weather"
SECONDS = 26


def ebb(t, beats, phase=0.0):
    """Restrict gusts to whole cycles over the length of the loop."""
    return np.sin(t * (TWOPI * beats / SECONDS) + phase)


def shower():
    rng = np.random.default_rng(42653)
    t = clock(SECONDS)
    out = stereo(SECONDS)
    wind = 0.71 + 0.082 * ebb(t, 2, 0.36) + 0.042 * ebb(t, 5, 0.96)
    roomtone = 0.431 * air(rng, t, 97, 568, True)
    for ear in range(2):
        patter = 0.47 * air(rng, t, 433, 2436, True) + 0.245 * air(rng, t, 2391, 5564, True)
        patter *= 0.94 + 0.048 * ebb(t, 7, ear * 0.731) + 0.072 * ebb(t, 2, 0.29)
        out[:, ear] = (roomtone + patter + 0.34 * air(rng, t, 122, 893, True)) * wind
    # Short taps on leaves and earth, in little flurries that wander in stereo.
    for i in range(2050):
        length = rng.uniform(0.026, 0.112)
        at = rng.uniform(0.0, SECONDS)
        tick = clock(length)
        h = rng.uniform(736.0, 4521.0)
        noise = air(rng, tick, h * 0.618, h * 1.754)
        pulse = shape(tick, 0.0008, 0.009) * np.exp(-tick / (length * 0.162))
        knock = 0.32 * np.sin(TWOPI * h * 0.474 * tick + 0.84 * np.sin(72.0 * tick))
        play(out, (noise + knock) * pulse, at, rng.uniform(0.298, 1.386), rng.uniform(-0.92, 0.92), loop=True)
    # A few drops from an eave land in puddles, below conversation frequencies.
    for _ in range(21):
        h = rng.uniform(318.0, 683.0)
        s = clock(0.132)
        b = np.sin(TWOPI * h * (s + 1.42 * s * s)) * np.exp(-s / 0.026)
        impact = b + 0.392 * air(rng, s, 312, 2367) * np.exp(-s / 0.0094)
        play(
            out,
            impact * shape(s, 0.0012, 0.033),
            rng.uniform(0.0, SECONDS),
            rng.uniform(0.51, 1.143),
            rng.uniform(-0.83, 0.83),
            True,
        )
    return room(rng, out, 0.133, 0.417, loop=True)


def winter():
    rng = np.random.default_rng(7871)
    t = clock(SECONDS)
    out = stereo(SECONDS)
    low = air(rng, t, 91, 313, True) * (0.516 + 0.174 * ebb(t, 3, 1.4))
    breeze = 0.533 + 0.137 * ebb(t, 2) + 0.118 * ebb(t, 5, 1.61)
    for ear in range(2):
        top = air(rng, t, 614, 1954, True) * (0.321 + 0.187 * ebb(t, 4, 1.42 + ear * 0.32))
        body = air(rng, t, 186, 667, True) * breeze
        whisper = 0.11 * air(rng, t, 1103, 3111, True) * (0.725 + 0.374 * ebb(t, 7, ear * 0.611))
        out[:, ear] = low + body + top + whisper
    return out


def build(name, wave, goal):
    synth.encode(name, wave, goal, loop=True, floor=74, ceiling=7231)
    path = synth.RENDER / (name + ".ogg")
    values = np.concatenate(list(sf.blocks(path, blocksize=8192)))
    step = np.sqrt(np.mean(np.diff(values, axis=0) ** 2))
    seam = np.max(abs(values[0] - values[-1]))
    true_peak = 20 * np.log10(np.max(abs(resample_poly(values, 4, 1, axis=0))))
    assert values.shape == (RATE * SECONDS, 2)
    assert abs(lufs(values) - goal) < 1.0
    assert true_peak < -5.0
    assert seam < step * 6.5
    assert np.max(abs(np.mean(values, axis=0))) < 0.0002
    print(f"Loop seam {seam:.6f}, ordinary step {step:.6f}, true peak {true_peak:.2f} dBTP")
    shutil.copyfile(path, DEST / path.name)


if __name__ == "__main__":
    build("rainfall", shower(), -34.6)
    build("winter", winter(), -40.5)

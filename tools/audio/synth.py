"""Puffin Bay audio workshop. Every instrument starts with oscillators or noise.

48 kHz, stereo, internal floating point. Notes can cross the loop boundary.
All signal functions return mono arrays until they are placed in a scene.
"""

from pathlib import Path

import numpy as np
import pyloudnorm
import soundfile as sf
from scipy import signal

RATE = 48000
TWOPI = np.pi * 2
ROOT = Path(__file__).resolve().parents[2]
RENDER = ROOT / "target" / "audio" / "render"
METER = pyloudnorm.Meter(RATE)


def clock(seconds):
    return np.arange(round(seconds * RATE), dtype=float) / RATE


def stereo(seconds):
    return np.zeros((round(seconds * RATE), 2), dtype=float)


def hz(midi):
    return 440 * 2 ** ((midi - 69) / 12)


def norm(x):
    return x / max(float(x.std()), 1e-9)


def shape(t, attack, release):
    """Short raised-cosine anti-click fades."""
    u = np.minimum(t / attack, (t[-1] - t) / release)
    return np.sin(np.clip(u, 0, 1) * np.pi / 2) ** 2


def curve(t, *knots):
    """Hermite interpolation of (seconds, value) pairs."""
    from scipy.interpolate import PchipInterpolator

    x, y = zip(*knots)
    return PchipInterpolator(x, y)(np.clip(t, x[0], x[-1]))


def filter_audio(x, low=0, high=0, order=2, loop=False):
    sos = signal.butter(
        order,
        (low, high) if low and high else (low or high),
        btype="band" if low and high else ("high" if low else "low"),
        fs=RATE,
        output="sos",
    )
    if loop:
        pre = min(len(x), int(RATE * 0.5))
        return signal.sosfilt(sos, np.concatenate((x[-pre:], x)), axis=0)[pre:]
    return signal.sosfilt(sos, x, axis=0)


def air(rng, t, low, high, loop=False):
    return norm(filter_audio(rng.standard_normal(len(t)), low, high, loop=loop))


def play(mix, sound, at, gain=1.0, pan=0.0, loop=False):
    """Constant power placement with exact modulo timing at the loop seam."""
    if sound.ndim == 1:
        level = np.array([np.sqrt(0.5 - 0.5 * pan), np.sqrt(0.5 + 0.5 * pan)]) * gain
        sound = sound[:, None] * level
    else:
        sound = sound * gain
    first = int(round(at * RATE))
    if loop:
        first %= len(mix)
        n = min(len(sound), len(mix) - first)
        mix[first : first + n] += sound[:n]
        if n < len(sound):
            mix[: len(sound) - n] += sound[n:]
    elif first < len(mix):
        mix[max(0, first) : min(first + len(sound), len(mix))] += sound[max(0, -first) : len(mix) - first]


def sweep(f0, f1, duration, decay, attack=0.003, harmonics=(1.0,)):
    t = clock(duration)
    phase = TWOPI * (f1 * t + (f0 - f1) * decay * 0.3 * (1.0 - np.exp(-t / (decay * 0.3))))
    body = sum(
        strength * np.sin((h + 1) * phase) * np.exp(-t * h / decay) for h, strength in enumerate(harmonics)
    )
    return body * np.exp(-t / decay) * shape(t, attack, min(0.04, duration * 0.25))


def wood(rng, f, duration=0.157, ring=0.055):
    """Short modal impact on a piece of wood, including finger contact."""
    t = clock(duration)
    pulse = air(rng, t, 400, 3150) * np.exp(-t / 0.0065) * 0.195
    for ratio, weight, decay in (
        (1.0, 1.0, 1.0),
        (1.54, 0.29, 0.62),
        (2.45, 0.39, 0.44),
        (4.91, 0.11, 0.25),
        (6.18, 0.065, 0.23),
    ):
        pulse += (
            weight * np.sin(TWOPI * t * f * ratio + rng.uniform(-0.1, 0.1)) * np.exp(-t / (ring * decay))
        )
    return pulse * shape(t, 0.0015, duration * 0.24)


def mallet(rng, f, duration=0.65, decay=0.21, metal=0.35):
    """Muted glass and felt mallet with an inharmonic strike transient."""
    t = clock(duration)
    fundamental = np.sin(TWOPI * t * f + 0.17 * np.exp(-t / 0.012))
    x = fundamental * np.exp(-t / decay)
    for ratio, gain, fall in (
        (2, 0.23, 0.56),
        (2.75, 0.083, 0.168),
        (4.08, 0.31 * metal, 0.284),
        (6.42, 0.092 * metal, 0.15),
    ):
        x += gain * np.sin(TWOPI * t * ratio * f) * np.exp(-t / (decay * fall))
    x += 0.113 * air(rng, t, 360, 2450) * np.exp(-t / 0.008)
    return x * shape(t, 0.0032, duration * 0.275)


def room(rng, mix, amount=0.11, tail=0.49, loop=False):
    """A stereo group of early reflections followed by a diffuse, dark tail."""
    t = clock(tail)
    mid = np.mean(mix, axis=1)
    out = mix.copy()
    for channel in range(2):
        ir = rng.standard_normal(len(t)) * (1 - np.exp(-t / 0.031)) * np.exp(-t * 6 / tail)
        ir[: round(RATE * 0.024)] = 0.0
        ir = filter_audio(ir, 190, 4900)
        ir /= np.linalg.norm(ir)
        for at, v in [
            (rng.uniform(0.017, 0.021), 0.33),
            (rng.uniform(0.033, 0.042), 0.31),
            (rng.uniform(0.048, 0.059), 0.27),
        ]:
            ir[int(at * RATE)] += v
        wet = signal.oaconvolve(mid, ir)
        out[:, channel] += amount * wet[: len(mix)]
        if loop:
            out[: len(t) - 1, channel] += amount * wet[len(mix) :]
    return out


def lufs(x):
    if len(x) < RATE * 0.42:
        x = np.pad(x, ((0, int(RATE * 0.42) - len(x)), (0, 0)))
    return METER.integrated_loudness(x)


def encode(name, mix, target, loop=False, floor=38, ceiling=14000, limit=-5.0):
    """Normalize to programme loudness, protect transients, then encode Vorbis."""
    x = filter_audio(mix, floor, ceiling, loop=loop)
    if not loop:
        x *= shape(clock(len(x) / RATE), 0.0015, 0.031)[:, None]
    now = lufs(x)
    x *= min(10 ** ((target - now) / 20), 10 ** (limit / 20) / np.max(np.abs(x)))
    # Remove any residual DC before an indefinitely looping source is mixed.
    x -= x.mean(axis=0)
    assert np.all(np.isfinite(x))
    path = RENDER / f"{name}.ogg"
    path.parent.mkdir(parents=True, exist_ok=True)
    # libsndfile's Vorbis backend allocates per-write scratch on the stack.
    with sf.SoundFile(path, "w", RATE, 2, format="OGG", subtype="VORBIS", compression_level=0.49) as f:
        for first in range(0, len(x), 8192):
            f.write(x[first : first + 8192])
    rendered = np.concatenate(list(sf.blocks(path, blocksize=8192)))
    assert sf.info(path).samplerate == RATE and rendered.shape == x.shape
    level = lufs(rendered)
    peak = 20 * np.log10(abs(rendered).max())
    print(
        f"{name:22s} {len(x) / RATE:7.3f} s  {level:6.2f} LUFS  {peak:6.2f} dBFS  {path.stat().st_size // 1024:4d} KiB"
    )

"""Synthesize the original ambience and interaction sounds. Requires ffmpeg."""
from array import array
from math import cos, exp, pi, sin, tau
import os
from pathlib import Path
from random import Random
import subprocess

DEST = Path(__file__).resolve().parents[1] / "game" / "sound"
RATE = 24000
RNG = Random(17762)


def write(name, channels, loop=False):
    dest = DEST / (name + (".ogg" if loop else ".wav"))
    interleaved = array("h")
    peak = max(abs(x) for channel in channels for x in channel)
    volume = min(0.89 / peak, 6)
    for frame in zip(*channels):
        interleaved.extend(round(32767 * x * volume) for x in frame)
    codec = ["-c:a", "libvorbis", "-q:a", "4"] if loop else ["-c:a", "pcm_s16le"]
    subprocess.run([os.environ.get("FFMPEG", "ffmpeg"), "-v", "error", "-y", "-f", "s16le",
                    "-ar", str(RATE), "-ac", str(len(channels)), "-i", "pipe:0",
                    "-map_metadata", "-1", *codec, str(dest)], input=interleaved.tobytes(), check=True)
    print(f"{dest.name}: {len(channels[0])/RATE:.2f}s, {dest.stat().st_size} bytes")


def gusts(length, offset):
    # A broad wind band plus the sibilant rustle at leaf tips. Wrap via
    # a crossfade: neither the noise nor its state jumps at the loop point.
    length = int(length * RATE)
    overlap = 2 * RATE
    data = array("f")
    bass = mid = hiss = upper = 0
    for i in range(length + overlap):
        t = i / RATE
        white = RNG.uniform(-1, 1)
        bass += 0.016 * (white - bass)
        mid += 0.095 * (white - mid)
        hiss += 0.24 * (white - hiss)
        upper += 0.63 * (white - upper)
        arc = 0.58 + 0.15 * sin(t * 0.75 + offset) + 0.17 * cos(t * 0.33 + 0.3 * offset)
        breath = 0.62 + 0.23 * sin(t * 1.37 + 2.7 + offset) * sin(t * 3.12)
        leaf = (upper-hiss) * (0.023 + 0.024*breath) * arc**2
        breeze = (0.83*bass + 0.19*(mid-bass)) * arc
        data.append(leaf + breeze)
    for i in range(overlap):
        k = (1 - cos(pi * i / overlap)) / 2
        data[i] = data[i+length] * (1-k) + data[i] * k
    return data[:length]


def skyline():
    stereo = [gusts(38, 0), gusts(38, 0.84)]
    # A small, high meadow bird. No repeating music underneath client audio.
    for ts, note, count, pan in [(4.5, 2921, 2, 0.29), (6.8, 2454, 3, 0.7),
                                 (18.7, 2731, 2, 0.73), (29.31, 2061, 4, 0.35)]:
        for b in range(count):
            phase = 0
            duration = RNG.uniform(0.098, 0.20)
            for i in range(int(RATE*duration)):
                j = int(RATE * (ts+0.249*b)) + i
                k = i / (RATE*duration)
                freq = note * (0.78 + 0.26*sin(pi*k) + k*0.13 + 0.067*sin(9.7*k+b))
                phase += tau * freq / RATE
                s = 0.014 * sin(phase) * sin(k*pi)**2
                stereo[0][j] += s * (1-pan)
                stereo[1][j] += s * pan
    write("pass", stereo, True)


def contact(name, sharpness):
    track = array("f")
    low = med = 0
    for i in range(int(RATE * 0.29)):
        t = i / RATE
        x = RNG.uniform(-1, 1)
        low += 0.071*(x-low)
        med += 0.45*(x-med)
        toe = max(0, t-0.042)
        attack = (1-exp(-t*440))*exp(-36*t)
        tail = (1-exp(-toe*135))*exp(-22*toe)
        wood = sin(tau*(149.0-132.0*t)*t)*exp(-41*t)
        track.append((low + 0.085*(med-low))*attack + sharpness*0.127*wood +
                     (0.27*low + (0.21-0.11*sharpness)*med)*tail)
    write(name, [track])


def bell():
    track = array("f")
    for i in range(int(RATE * 1.75)):
        t = i / RATE
        sample = 0.0
        for ratio, strength, decay in [(1, 0.31, 4.8), (2.004, 0.061, 6.9), (2.998, 0.028, 11)]:
            sample += strength * sin(tau * 523.25 * ratio * t) * exp(-decay*t)
        track.append(sample * (1-exp(-260*t)))
    write("brass", [track])


if __name__ == "__main__":
    DEST.mkdir(exist_ok=True)
    contact("dust", 0.22)
    contact("stone", 0.95)
    bell()
    skyline()

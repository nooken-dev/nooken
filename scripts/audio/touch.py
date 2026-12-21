"""Cut relative to the heel or switch transient, shape, layer, and check masters.

Use --press with an input directory of local .wav and -params.json takes. No
authority, studio session or source recording is needed for --verify (default).
"""
import argparse
import json
from pathlib import Path

from press import FS, GAME, amp, db, edge, layer, level, peak, wave, np, sf, signal

OUT = GAME / "touch"
# Peak times identify individual events in a single recorded take. The clips
# are centered around the character, never tied to the user's speaker layout.
ACCENTS = {
    "earth": [.450, 1.065, 1.770, 2.480, 3.125, 3.755, 4.445, 5.180],
    "lawn": [.570, 1.555, 2.700, 3.620],
    "sand": [.335, 1.300, 2.175, 2.995],
    "snow": [.230, .830, 2.235, 4.080],
    "tiles": [.960, 2.360, 3.645, 5.105],
    "wood": [1.415, 2.210, 3.115, 4.495],
    "planks": [.595, 1.110, 3.160, 4.215],
    "cloth": [1.240, 1.750, 2.275, 2.790, 3.325, 3.855, 4.330, 4.820],
    "dune": [1.510, 2.800, 3.850, 4.770],
    "splash": [.200, 1.020, 1.885, 2.690, 3.600, 4.410, 5.185, 6.045],
    "hall": [.365, .990, 2.230, 3.325, 4.425, 5.670],
    "patter": [.280, 2.935, 4.165, 5.160],
    "shallows": [.105, 1.295, 3.615, 4.660],
    "rug": [1.480, 3.010, 4.240, 5.230],
    "keymaple": [1.068, 2.868, 3.866, 5.020],
    "keyceramic": [.338, .982, 1.840, 2.942],
    "keyfelt": [.956, 1.082, 1.478, 1.600],
    "keyink": [.470, 1.520, 3.404, 4.454],
    "keyspace": [1.318, 2.676, 5.450],
}
# Material, gain, relative pitch, offset in seconds. Level each part
# individually before blending so the fibres survive the weight of the heel.
STEPS = {
    "dirt": [("earth", 1., 1.04, 0.), ("dune", .24, 1.29, .015)],
    "grass": [("cloth", .82, 1.15, 0.), ("lawn", .38, 1.16, .002), ("earth", .32, 1.12, .004)],
    "wood": [("planks", .57, 1.08, .0), ("wood", .64, 1.15, .008)],
    "rug": [("rug", .75, 1.10, 0.), ("cloth", .65, 1.21, .003)],
    "sand": [("dune", .6, 1.17, .003), ("sand", .28, .8, .002), ("cloth", 1., 1.04, .0)],
    "stone": [("hall", .82, 1.09, .0), ("tiles", .58, 1.3, .007)],
    "water": [("splash", .83, .83, .0), ("shallows", .25, 1.13, .026), ("patter", .37, .81, .068)],
    "snow": [("snow", .74, 1.0, .0), ("cloth", .52, 1.05, .001), ("lawn", .14, .76, .011)],
    "wet": [("hall", .62, 1.04, .0), ("patter", .29, 1.12, .015), ("splash", .21, .82, .003)],
}
KEYS = {
    "maple": [("keymaple", .9, .99, .0), ("keyspace", .21, 1.32, .004)],
    "porcelain": [("keyceramic", .68, .86, .0), ("keymaple", .38, 1.08, .003)],
    "felt": [("keyfelt", .93, .97, .0), ("keyspace", .13, 1.18, .004)],
    "ink": [("keyink", .75, .93, .0), ("keyspace", .42, 1.24, .005)],
}
GUESTS = {
    "otter": [
        [("guestchirp", 2.11, 2.65, .0, 1.19, 1.), ("puffinHello", 1.173, 1.48, .283, .70, .34)],
        [("guestchirp", 3.93, 4.53, .0, 1.06, .95), ("guestchirp", 5.12, 5.55, .29, 1.36, .42)],
        [("guestchirp", 5.10, 5.65, .0, 1.21, .93), ("guestchirp", 2.11, 2.53, .19, .95, .49)],
    ],
    "puffin": [
        [("puffinHello", .018, .94, .0, 1.05, 1.), ("guestwings", .36, .72, .035, 1.17, .12)],
        [("puffinHello", 2.16, 2.70, .0, .88, 1.), ("guestwings", 1.61, 2.14, .06, 1.18, .15)],
        [("puffinHello", 3.15, 3.94, .0, 1.07, 1.), ("guestwings", 4.76, 5.18, .02, .93, .16)],
    ]
}
NAMES = {**{k: 4 for k in STEPS | KEYS}, **{k: len(v) for k,v in GUESTS.items()}}
used = set()


def recorded(folder, key, start, end, offset, speed, weight):
    used.add(key)
    frame, data = layer(folder, key, start, end, offset, speed, 1.)
    # Fit the small room in the visual scene. Keep a little air above the
    # hammer's attack without a sharp spike on headphones.
    roll = 5800 if key.startswith("key") else 8100
    high = 108 if key in ("walk_planks", "walk_cloth") else 80
    data = signal.sosfilt(signal.butter(2, [high,roll], fs=FS, btype="bandpass",output="sos"), data, axis=0)
    data = data.mean(axis=1, keepdims=True)
    onset = np.argmax(np.abs(data[:, 0]) > .075 * np.max(np.abs(data)))
    data = edge(data[max(0, onset-round(.003*FS)):], .0014, .034)
    return frame, weight * data * amp(-25.-level(data))


def edit(src, key, i):
    if key in GUESTS:
        parts = [recorded(src,*part) for part in GUESTS[key][i]]
    else:
        parts = []
        for k, weight, pitch, delay in (STEPS | KEYS)[key]:
            center = ACCENTS[k][i%len(ACCENTS[k])]
            if key in KEYS:
                lead, tail = .016, (.092 if k=="keyfelt" else .126)
            else:
                lead, tail = .059, .192
            source = k if k.startswith("key") else "walk_"+k
            parts.append(recorded(src,source,max(center-lead,0.),center+tail,delay,pitch,weight))
    total = max(a+len(v) for a,v in parts)
    out = np.zeros((total,1))
    for at, sample in parts:
        out[at:at+len(sample)] += sample
    return edge(out, .0006, .018)


def gain(key):
    if key in GUESTS: return -30.0
    if key in KEYS: return -41.0 if key=="felt" else -38.0
    return {"rug":-41.7, "water":-37.5, "grass":-40., "snow":-39.5}.get(key,-39.3)


def master(path, x, key):
    # Godot expands mono to both channels. Calibrate using the stereo signal.
    x *= amp(gain(key) - level(np.repeat(x,2,axis=1)))
    top = amp(-15.5 if key in GUESTS else -18.5)
    x = top * np.tanh(x/top)
    sf.write(path, x, FS, format="OGG", subtype="VORBIS", compression_level=.33)


def verify(path, key):
    x, sr = wave(path)
    assert sr == FS and x.shape[1] == 1
    measured = level(np.repeat(x, 2, axis=1))
    ceiling = db(peak(x))
    assert gain(key)-4.4 < measured < gain(key)+1.5, (path,measured)
    assert -45 < ceiling < -13, (path,ceiling)
    first = np.flatnonzero(np.abs(x[:,0])>.08*np.max(abs(x)))[0]/sr
    assert first < .035, (path,first)
    assert np.max(abs(x[-min(48,len(x)):])) < .002, path
    return {"lufs":round(measured,1), "peak": round(ceiling,1), "ms": round(1000*len(x)/FS)}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--press",type=Path)
    cli.add_argument("--out",type=Path,default=OUT)
    args=cli.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    results={}
    for key,n in NAMES.items():
        batch=[]
        for i in range(n):
            stem=key+str(i)
            path=args.out/(stem+".ogg")
            if args.press: master(path,edit(args.press,key,i),key)
            results[stem]=verify(path,key)
            batch.append(results[stem])
        print(f"{n} {key:12}   avg {np.mean([b['lufs'] for b in batch]):6.1f} LUFS  max {max(b['peak'] for b in batch):6.1f} dBTP")
    if args.press:
        takes={}
        for src in sorted(used):
            raw = json.loads((args.press/(src+"-params.json")).read_text(encoding="utf-8-sig"))
            takes[src]={k:v for k,v in raw.items() if k not in ["return_media","cancel_id"]}
            takes[src]["variant"]="Q8_0"
        manifest={"inputs":takes,"masters":results}
        (Path(__file__).parent/"touch.json").write_text(json.dumps(manifest,indent=2)+"\n",encoding="utf-8")


if __name__=="__main__":
    main()


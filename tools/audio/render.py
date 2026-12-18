"""Recreate all sound assets. Run from the repository root with Python 3.13."""

import argparse
import shutil
import sys

sys.dont_write_bytecode = True

from scipy.signal import resample_poly

import foley
import shore
import tidepool
from synth import RATE, RENDER, ROOT, lufs, np, sf


def verify():
    paths = sorted(RENDER.rglob("*.ogg"))
    assert len(paths) == 37, "Incomplete audio set"
    for path in paths:
        x = np.concatenate(list(sf.blocks(path, blocksize=8192)))
        assert x.shape[1] == 2 and np.all(np.isfinite(x))
        assert sf.info(path).samplerate == RATE
        loudness = lufs(x)
        assert -41.0 < loudness < -20.0, (path, loudness)
        assert abs(np.mean(x, axis=0)).max() < 0.002, path
        if path.name == "tidepool.ogg":
            assert len(x) == RATE * 80
        # Check reconstructed transient peaks, even between sample instants.
        peak = 20 * np.log10(np.max(abs(resample_poly(x, 4, 1, axis=0))))
        assert peak < -3.0, (path, peak)
        edge = ""
        if path.parent == RENDER:
            seam = abs(x[-1] - x[0]).max()
            typical = np.sqrt(np.square(np.diff(x, axis=0)).mean())
            assert seam < max(0.008, typical * 7.5), (path, seam)
            edge = f"   seam {seam:.5f} (ordinary step {typical:.5f})"
        print(f"{path.stem:16s} {loudness:6.2f} LUFS   {peak:6.2f} dBTP{edge}")
    print("Verified", len(paths), "stereo clips")
    return paths


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify-only", action="store_true", help="Check already rendered Vorbis files")
    opts = parser.parse_args()
    if not opts.verify_only:
        foley.steps()
        foley.events()
        shore.meadow()
        shore.coast()
        shore.night()
        shore.birds()
        tidepool.compose()
    for path in verify():
        if not opts.verify_only:
            destination = ROOT / "island" / "audio" / path.relative_to(RENDER)
            destination.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(path, destination)


if __name__ == "__main__":
    main()

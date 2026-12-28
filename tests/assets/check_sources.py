"""Re-export the selected Blender libraries and compare the shipping assets."""

import argparse
from hashlib import sha256
import os
from pathlib import Path
import subprocess
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
MASTERS = ROOT / "assets"
PLUGINS = ROOT / "plugins"
SAMPLES = ROOT / "game/assets/art/samples/addons"
EXPORTERS = {
    path.parent.name: path for path in MASTERS.glob("*/export.py")
}
EXPORTERS.update({
    "christmas": PLUGINS / "art/christmas/export.py",
    "harbor-notes": PLUGINS / "harbor-notes/pack.py",
    "moon": PLUGINS / "art/moon/export.py",
    "snapmaker": PLUGINS / "art/snapmaker/export.py",
    "people": MASTERS / "people/export_wearables.py",
    "studio": ROOT / "scripts/art/export_props.py",
})


def check_samples():
    """The offline chooser pins the exact archives it can open."""
    fixture = (ROOT / "tests/game/fixtures/sample_addons.gd").read_text(encoding="utf-8")
    guide = (SAMPLES / "README.md").read_text(encoding="utf-8")
    for package in sorted(SAMPLES.glob("*.zip")):
        digest = sha256(package.read_bytes()).hexdigest()
        if digest not in fixture or digest not in guide:
            raise ValueError(f"Check the sample chooser and README digest for {package.name}")
        with ZipFile(package) as archive:
            damaged = archive.testzip()
            if damaged:
                raise ValueError(f"Damaged entry in {package.name} / {damaged}")
            if package.stem == "harbor-robot":
                for part in ["plugin.json", "harbor-robot.glb"]:
                    source = ROOT / "plugins/harbor-robot" / part
                    if archive.read(part) != source.read_bytes():
                        raise ValueError(f"Repackage Harbor Robot after editing {part}")
        print("Verified", package.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", default=os.environ.get("BLENDER", "blender"),
                        help="path to the Blender 5.2.3 executable")
    parser.add_argument("libraries", nargs="*", help="library names, or all by default")
    args = parser.parse_args()
    names = args.libraries or sorted(EXPORTERS)
    unknown = set(names).difference(EXPORTERS)
    if unknown:
        parser.error(f"Unknown libraries {sorted(unknown)}. Choose from {sorted(EXPORTERS)}")
    for name in names:
        print(f"Checking {name}", flush=True)
        subprocess.run([
            args.blender, "--background", "--factory-startup", "--disable-autoexec",
            "--threads", "2", "--python-exit-code", "1", "--python",
            str(EXPORTERS[name]), "--", "--check",
        ], cwd=ROOT, check=True)
    if {"characters", "harbor-notes"}.intersection(names):
        check_samples()
    print(f"Verified {len(names)} Blender libraries")


if __name__ == "__main__":
    main()

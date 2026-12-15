"""Build disposable Windows resources on ext4 with Linux Godot and Linux imports."""

from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile


def build(cache, engine):
    game = cache / "island"
    artifact = cache / "presenter.pck"
    dll = game / "bin/gameos_bridge.dll"
    preset = Path("island/export_presets.cfg")
    if artifact.is_file() and all(
        path.stat().st_mtime_ns <= artifact.stat().st_mtime_ns
        for path in [Path(__file__), cache / "imported", preset]
    ):
        return
    # Use a separate pack project. Neither the source checkout nor the
    # runtime used for Linux apps should get an absolute Windows DLL path.
    with tempfile.TemporaryDirectory(dir=cache) as directory:
        root = Path(directory)
        export = root / "game"
        shutil.copytree(game, export, ignore=shutil.ignore_patterns("*.dll", "logs"))
        # The local developer build includes QA scripts. No game profiles,
        # agent settings or app files belong in this directory.
        (export / preset.name).write_text(preset.read_text().replace("qa/*,", ""))
        config = export / "gameos.gdextension"
        win_path = subprocess.check_output(["wslpath", "-m", dll], text=True).strip()
        config.write_text(config.read_text()
                          .replace("res://bin/gameos_bridge.dll", win_path)
                          .replace("res://bin/gameos_bridge.release.dll", win_path))
        project = export / "project.godot"
        project.write_text(project.read_text().replace(
            'custom_user_dir_name="GameOS/Puffin Bay"',
            'custom_user_dir_name="GameOS/Puffin Renderer"'))
        packed = root / "presenter.pck"
        log = cache / "pack.log"
        with log.open("wb") as stream:
            outcome = subprocess.run([engine, "--headless", "--path", export,
                                      "--export-pack", "Windows Desktop", packed],
                                     stdout=stream, stderr=subprocess.STDOUT)
        if outcome.returncode or not packed.is_file() or any(
            line.startswith(("ERROR:", "SCRIPT ERROR:"))
            for line in log.read_text(errors="replace").splitlines()
        ):
            raise SystemExit(f"Godot could not build the renderer resources. See {log}")
        os.replace(packed, artifact)


if __name__ == "__main__":
    build(Path(sys.argv[1]).resolve(), sys.argv[2])

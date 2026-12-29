#!/usr/bin/env python3
"""Stage the game's pinned official plugin build inputs in a source release."""

import argparse
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

GAME = Path(__file__).resolve().parents[2]
OFFICIAL_PLUGINS = "https://github.com/nooken-dev/nooken-plugins.git"
GAME_REPOSITORY = "https://github.com/nooken-dev/nooken.git"
BUILD_INPUTS = ("christmas", "moon", "office", "tailscale")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision")
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"[a-f0-9]{40}", args.revision):
        parser.error("Expected a full game commit SHA.")
    checkout = GAME / "plugins"
    destination = args.destination.resolve() / "plugins"
    destination.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory() as folder:
        temporary = Path(folder)
        if (GAME / ".git").exists():
            commit = plugin_pin(GAME, args.revision)
            if not (checkout / ".git").exists():
                parser.error("Initialize the official plugins with git submodule update --init plugins.")
            git = ["git", "-C", checkout]
        else:
            git = ["git", "-C", temporary]
            subprocess.run([*git, "init", "--bare", "--quiet"], check=True)
            subprocess.run(
                [*git, "fetch", "--depth=1", "--filter=blob:none", GAME_REPOSITORY, args.revision],
                check=True,
            )
            commit = plugin_pin(temporary, args.revision)
            subprocess.run([*git, "fetch", "--depth=1", OFFICIAL_PLUGINS, commit], check=True)

        archive = temporary / "plugins.tar"
        inputs = [f"plugins/{slug}" for slug in BUILD_INPUTS]
        # Older game commits can still be staged for the desktop demos.
        tutorial = subprocess.run([*git, "cat-file", "-e", f"{commit}:plugins/tutorial"], capture_output=True)
        if tutorial.returncode == 0:
            inputs.extend(("plugins/tutorial", "scripts/package_tutorial.py"))
        subprocess.run([*git, "archive", "-o", archive, commit, *inputs], check=True)
        subprocess.run(["tar", "-xf", archive, "-C", destination], check=True)


def plugin_pin(checkout: Path, revision: str) -> str:
    gitlink = subprocess.check_output(
        ["git", "ls-tree", revision, "--", "plugins"], cwd=checkout, text=True,
    ).split()
    if len(gitlink) == 4 and gitlink[:2] == ["160000", "commit"]:
        return gitlink[2]
    raise ValueError("The game revision must pin the official plugins submodule.")


if __name__ == "__main__":
    main()

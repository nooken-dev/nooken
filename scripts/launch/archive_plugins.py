#!/usr/bin/env python3
"""Stage the game's pinned official plugin build inputs in a source release."""

import argparse
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from urllib.request import urlopen

GAME = Path(__file__).resolve().parents[2]
OFFICIAL_PLUGINS = "https://github.com/nooken-dev/nooken-plugins.git"
GAME_TREES = "https://api.github.com/repos/nooken-dev/nooken/git/trees/"
BUILD_INPUTS = ("christmas", "moon", "office", "snapmaker", "tailscale")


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
            commit = local_pin(args.revision)
            if not (checkout / ".git").exists():
                parser.error("Initialize the official plugins with git submodule update --init plugins.")
            git = ["git", "-C", checkout]
        else:
            commit = published_pin(args.revision)
            git = ["git", "-C", temporary]
            subprocess.run([*git, "init", "--bare", "--quiet"], check=True)
            subprocess.run([*git, "fetch", "--depth=1", OFFICIAL_PLUGINS, commit], check=True)

        archive = temporary / "plugins.tar"
        subprocess.run([*git, "archive", "-o", archive, commit, *BUILD_INPUTS], check=True)
        subprocess.run(["tar", "-xf", archive, "-C", destination], check=True)


def local_pin(revision: str) -> str:
    gitlink = subprocess.check_output(
        ["git", "ls-tree", revision, "--", "plugins"], cwd=GAME, text=True,
    ).split()
    if len(gitlink) == 4 and gitlink[:2] == ["160000", "commit"]:
        return gitlink[2]
    raise ValueError("The game revision must pin the official plugins submodule.")


def published_pin(revision: str) -> str:
    with urlopen(GAME_TREES + revision, timeout=30) as response:
        tree = json.load(response)["tree"]
    for entry in tree:
        if entry["path"] == "plugins" and entry["type"] == "commit":
            commit = entry["sha"]
            if re.fullmatch(r"[a-f0-9]{40}", commit):
                return commit
    raise ValueError("The published game revision has no official plugin pin.")


if __name__ == "__main__":
    main()

"""Build all scenery assets or a named subset from Blender's command line."""

import sys
from pathlib import Path


def main():
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import buildings
    import garden
    import harbor

    steps = {
        "pear_tree": garden.orchard,
        "pear_tree_near": lambda: garden.orchard(detailed=True),
        "fir": garden.pine,
        "bush": garden.hedge,
        "flowers": garden.flowers,
        "rock": garden.pebble,
        "lamp": buildings.street_lamp,
        "mailbox": buildings.mail,
        "fence": buildings.railing,
        "house": buildings.cottage,
        "shop": buildings.store,
        "pier": harbor.pier,
        "headland": harbor.headland,
        "islet": harbor.horizon,
        "ridge": harbor.mountains,
        "shoal": harbor.shoals,
        "verge": harbor.verge,
        "shingle": harbor.tidepool,
        "starfish": harbor.starfish,
        "cloud": harbor.cloud,
        "gull": harbor.gull,
        "butterfly": harbor.butterfly,
        "dinghy": harbor.boat,
        "sloop": harbor.yacht,
    }
    requests = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    if "--list" in requests:
        print(", ".join(steps))
        return
    unknown = set(requests).difference(steps)
    if unknown:
        raise ValueError(f"Unknown scenery assets {sorted(unknown)}. Pass --list to see the catalogue.")
    for step in requests or steps:
        steps[step]()


if __name__ == "__main__":
    main()

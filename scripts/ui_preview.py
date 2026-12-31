"""Read game sources for localization, theme checks and external UI tools."""
import json
import re
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ISLAND = ROOT / "game"


def source(path):
    return path.read_text(encoding="utf8")


def script_json(data, *, indent=None):
    """Never let a name, guide comment or configuration value terminate an inline script."""
    separators = (",", ":") if indent is None else None
    return json.dumps(data, ensure_ascii=False, indent=indent, separators=separators, allow_nan=False).replace("<", r"\u003c")


def gd_literal(text, key, references=()):
    """The game declares these static dictionaries and lists as JSON-compatible literals."""
    start = re.search(r"^const " + key + r"\s*(?::\s*(?:Array\s*)?)?=\s*", text, re.M)
    if not start:
        raise ValueError(f"Missing game constant {key}")
    lines = text[start.end():].splitlines()
    body = "\n".join(line for line in lines if not line.lstrip().startswith("#"))
    # The PC apps chapter is included once, directly from WORKSPACE.
    if key == "LINUX_TOPICS":
        body = body.replace('"PC apps": WORKSPACE,', "")
    for ref in references:
        value = script_json(gd_literal(text, ref))
        body = re.sub(r":\s*" + ref + r"\b", ":" + value, body)
        body = re.sub(r"^(\s*)" + ref + r"\s*:", lambda match: match[1] + value + ":", body, flags=re.M)
    return json.JSONDecoder().raw_decode(re.sub(r",\s*([\]}])", r"\1", body))[0]


def stock_entries():
    """Only include stock sources. Local settings and profiles never enter the reference."""
    fragments = sorted((ISLAND / "config.d").glob("*.toml"), key=lambda p: p.name)
    for path in [ISLAND / "game.toml", *fragments]:
        if "." in path.stem:
            continue
        text = source(path)
        config = tomllib.loads(text)
        file = path.relative_to(ISLAND).as_posix()
        comments = []
        section = ""
        group = config
        for line in text.splitlines():
            line = line.strip()
            header = re.match(r"^\[([^\]]+)\]", line)
            field = re.match(r"^([\w-]+)\s*=", line)
            if header:
                section = header[1]
                group = config
                for key in section.split("."):
                    group = group[key]
            elif line.startswith("#"):
                comments.append(line[1:].strip())
                continue
            elif field:
                key = field[1]
                yield [section, key, script_json(group[key]), " ".join(comments), file]
            comments = []


BUILD_PLUGINS = ("christmas", "office", "tailscale")


def game_sources():
    for path in sorted(ISLAND.rglob("*.gd")):
        relative = path.relative_to(ISLAND).parts
        if relative[0] in (".godot", "addons", "qa") or relative[:2] == ("plugins", "external"):
            continue
        yield path
    for name in BUILD_PLUGINS:
        yield from sorted((ROOT / "plugins/plugins" / name / "godot").rglob("*.gd"))

"""Check Nooken's gettext catalogs against the shipping game sources."""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
import json
from pathlib import Path
import re
import sys
from zipfile import ZipFile

from scripts.ui_preview import BUILD_PLUGINS, gd_literal, stock_entries

ROOT = Path(__file__).resolve().parents[1]
LOCALES = {"en": 2, "pt_BR": 2, "zh_CN": 1}
FOLDER = ROOT / "game/localization"
IDENTICAL = json.loads((ROOT / "tests/localization/identical.json").read_text(encoding="utf-8"))
STRING = r'"""(?:\\.|(?!""")[\s\S])*"""|"(?:\\.|[^"\\\n])*"'
TOKENS = re.compile(rf"\#[^\n]*|{STRING}|[A-Za-z_]\w*|==|!=|[^\s]")
PRINTF = re.compile(r"%%|%[-+0#]*\d*(?:\.\d+)?[vscdboxXoefgG]")
FIELDS = re.compile(r"\{[\w.-]+\}")
BBCODE = re.compile(r"\[/?(?:b|i|u|s|url|img|color|font|code)(?:=[^\]]+)?\]")
WORDS = re.compile(r"[^\W\d_]{2,}", re.UNICODE)
# A short label accidentally repeated dozens of times can expand a whole
# menu. Ignore legitimate repeated key names already present in the source.
REPEATED = re.compile(r"([^\W\d_][^\n]{0,31}?)\1{5,}", re.IGNORECASE)
TEXT_PROPERTIES = {"text", "title", "tooltip_text", "placeholder_text", "dialog_text",
                   "accessibility_name", "accessibility_description"}
PAINT_ARGS = {
    "primary": (1,), "secondary": (1,), "cancel": (1,), "danger": (1,),
    "txt": (1,), "button": (1,), "round_btn": (2,), "dropdown": (1,), "toggle": (1,),
    "input": (1,), "text_box": (1, 3), "key": (1,), "badge": (1,), "category": (1,), "badge_button": (2,),
}
UI_WRAPPERS = {
    "_directory": {"setup": (1,)},
    "MenuLayout": {"link": (2, 3), "section": (1,), "hint": (1,)},
    "page": {"section": (1,), "preference": (1, 2), "link": (1,)},
    "directory": {"plugin_device": (1, 2)},
    "options": {"_switch": (2, 3)},
}
CONTROL_ARGS = {"add_item": (0,), "add_icon_item": (1,), "set_item_text": (1,),
                "set_item_tooltip": (1,), "set_text": (0,), "draw_string": (2,), "toast": (0,)}
# These tables also contain stable identifiers or appear in the preview generator.
# Descriptors remain English source messages until their rendering code requests them.
GDSCRIPT_DATA = {
    "game/localization/l10n.gd": {"DAYS": "values", "SHORT_DAYS": "values", "MONTHS": "values", "SHORT_MONTHS": "values"},
    "game/ui/menu_book.gd": {"SETTINGS": "first", "TITLES": "values"},
    "game/ui/project_drawer.gd": {"CATEGORIES": "keys"},
    "game/ui/settings/destinations.gd": {"DESTINATIONS": "destinations"},
    "game/features/objects/kit.gd": {"STYLES": "values"},
    "game/ui/settings/settings_view.gd": {
        "COLOR_THEME": "values", "ACCENT_COLOR": "values", "MAIN_CHANNELS": "values", "GRAPHICS_QUALITY": "values",
        "MOUSE_POINTER": "values", "POCKETS_POSITION": "values", "SHARING_POSITION": "values",
        "INTERFACE_LANGUAGE": "language",
    },
    "game/ui/settings/system_panel.gd": {"TABS": "first", "ACTIONS": (0, 2)},
    "game/ui/settings/controls.gd": {"PROFILES": (0, 2), "SESSION": "first", "LOCKERS": "values"},
    "game/ui/settings/connections.gd": {"TITLES": "values", "ACTIONS": "values"},
    "game/ui/settings/hud_animation.gd": {"TIMINGS": "values", "TIMING_HINTS": "values"},
    "game/ui/settings/shortcut_editor.gd": {"MANAGED": "values", "CIRCLES_HELP": "values"},
    "game/ui/settings/stock_settings.gd": {
        "WINDOW_GROUPS": "keys", "WINDOW_SECTIONS": "values", "WINDOW_LABELS": "values", "WINDOW_ENUM_LABELS": "values",
    },
    "game/ui/settings/window_preview.gd": {"NOTES": "values"},
    "game/desktop/layout_picker.gd": {"CHOICES": (1, 2)},
    "game/desktop/keybindings.gd": {"GROUPS": "keys"},
    "game/desktop/dock_items.gd": {"CONTROLS": "first"},
    "game/plugins/bundled/watch/watch_readings.gd": {"HUD_METRICS": ("caption", "label", "detail"), "LABELS": "values"},
    "game/plugins/bundled/watch/wristwatch.gd": {"STRAPS": "values"},
    "plugins/plugins/tailscale/godot/panel.gd": {"TABS": "values"},
    "game/ui/options.gd": {"LIGHTS": "values", "WEATHER": "values", "DETAIL": "values", "SESSION_PROMPTS": "values", "DOCK_LABELS": "values"},
    "game/ui/catalog.gd": {"HOME_HELP": "values", "INSTRUCTIONS": "values", "NAMES": "values", "CATEGORIES": "values"},
    "game/ui/settings/guide.gd": {"CHAPTERS": "topics", "WORKSPACE": "topics", "LINUX_TOPICS": "topics"},
    "game/ui/hud_shortcuts.gd": {"EDIT_HINT": "values", "TIPS": "values", "DIRECTIONS": "values", "PLACEMENTS": "values"},
    "game/ui/hud_motion.gd": {"STYLES": "values"},
    "plugins/plugins/tutorial/godot/windows.gd": {"LESSONS": (0, 1, 2)},
    "game/plugins/host/package.gd": {"PERMISSIONS": "values"},
    "game/plugins/host/optional.gd": {"PERMISSIONS": "values"},
    "game/plugins/host/content.gd": {"GROUPS": "first", "ACTIONS": "values"},
    "game/runtime/state.gd": {"POCKET_FULL": "values"},
    "game/world/graphics_effects.gd": {
        "GROUPS": "values", "ENTRIES": ("label", "hint", "amount"), "TUNING": "graphics_tuning",
    },
}
JSON_DATA = (
    "platform/bridge/catalog.json",
)


@dataclass(frozen=True, order=True)
class Message:
    source: str
    context: str = ""


@dataclass(frozen=True)
class Entry:
    plural: str
    values: tuple[str, ...]


def walk_strings(value):
    if isinstance(value, str):
        if value.strip():
            yield value
    elif isinstance(value, dict):
        for field in value.values():
            yield from walk_strings(field)
    elif isinstance(value, (tuple, list)):
        for field in value:
            yield from walk_strings(field)


def data_strings(value, mode):
    if mode == "values":
        yield from walk_strings(value)
    elif mode == "first" or isinstance(mode, tuple):
        positions = (0,) if mode == "first" else mode
        for labels in value.values() if isinstance(value, dict) else value:
            for position in positions:
                yield labels[position]
    elif mode == "graphics_tuning":
        for options in value.values():
            yield from data_strings(options, ("label", "hint"))
    elif mode == "language":
        yield value["label"]
        yield value["hint"]
    elif mode == "manifest":
        yield value["name"]
        yield value["description"]
    elif mode == "keys":
        yield from value
    elif mode == "destinations":
        for category in value.values():
            for item in category:
                yield item[1]
                # Weather labels are catalogued separately with their context.
                if len(item) > 4 and item[0] != "weather0":
                    yield from item[4]
    elif mode == "topics":
        topics = [value] if isinstance(value, dict) and "name" in value else value
        if isinstance(topics, dict):
            topics = topics.values()
        for topic in topics:
            for field in ("name", "title", "tip"):
                if topic.get(field):
                    yield topic[field]
            for field in ("action", "also", "extra"):
                if topic.get(field):
                    yield topic[field][0]
            for chord, label in topic.get("keys", []):
                if chord and WORDS.search(chord):
                    yield chord
                yield label
    else:
        raise ValueError(f"Unknown message extraction mode {mode}")


def json_descriptors(value):
    if isinstance(value, dict):
        for field, item in value.items():
            if field in {"name", "description", "section"} and isinstance(item, str):
                yield item
            else:
                yield from json_descriptors(item)
    elif isinstance(value, list):
        for item in value:
            yield from json_descriptors(item)


def literal(raw):
    return raw[3:-3] if raw.startswith('"""') else json.loads(raw)


def gd_sources():
    for parent in (ROOT / "game", ROOT / "plugins"):
        for path in sorted(parent.rglob("*.gd")):
            relative = path.relative_to(ROOT)
            if tuple(relative.parts[:2]) in {("game", "qa"), ("game", "addons")}:
                continue
            if tuple(relative.parts[:3]) == ("game", "plugins", "external") or ".godot" in relative.parts:
                continue
            if relative.parts[:2] == ("plugins", "plugins") and relative.parts[2] not in (*BUILD_PLUGINS, "tutorial"):
                continue
            yield path


def scan_gd(source: str):
    """Track call arguments so paths, glyph IDs and user values stay outside checks."""
    tokens = [token for token in TOKENS.finditer(source) if not token[0].startswith("#")]
    stack = []
    for index, token in enumerate(tokens):
        word = token[0]
        previous = tokens[index - 1][0] if index else ""
        following = tokens[index + 1][0] if index + 1 < len(tokens) else ""
        if word in ("(", "[", "{"):
            owner = tokens[index - 3][0] if index >= 3 and tokens[index - 2][0] == "." else ""
            declaration = index >= 2 and tokens[index - 2][0] == "func"
            stack.append([owner, previous if word == "(" and not declaration else "", 0, index])
        elif word in (")", "]", "}"):
            if stack:
                stack.pop()
        elif word == "," and stack:
            stack[-1][2] += 1
        elif word.startswith('"'):
            try:
                value = literal(word)
            except json.JSONDecodeError:
                continue
            owner, method, argument, call = stack[-1] if stack else ("", "", -1, 0)
            position = source.count("\n", 0, token.start()) + 1
            if owner == "L10n" and method in {"text", "plural"}:
                if argument:
                    continue
                following_tokens = [entry[0] for entry in tokens[index + 1:index + 12]]
                plural = ""
                context = ""
                if method == "plural" and following_tokens[:1] == [","] and following_tokens[1].startswith('"'):
                    plural = literal(following_tokens[1])
                elif method == "text" and following_tokens[:2] == [",", "&"] and following_tokens[2].startswith('"'):
                    context = literal(following_tokens[2])
                if value.strip():
                    yield Message(value, context), plural, position
                continue
            if not WORDS.search(PRINTF.sub("", value)) or previous in {"^", "==", "!=", "in"} or following in {"==", "!=", ":"}:
                continue
            if value in {"http://", "https://", "http://…", "https://…"}:
                continue
            line_start = source.rfind("\n", 0, token.start()) + 1
            line_end = source.find("\n", token.end())
            if "# l10n: verbatim" in source[line_start:line_end if line_end != -1 else None]:
                continue
            # Options translates inline choice labels when it builds the buttons.
            if len(stack) > 1 and tokens[call][0] == "[" and stack[-2][1:3] == ["_choices", 2]:
                yield Message(value), "", position
                continue
            label_argument = (owner in {"U", "Paint"} and argument in PAINT_ARGS.get(method, ())) \
                or argument in UI_WRAPPERS.get(owner, {}).get(method, ()) \
                or (index != call and argument in CONTROL_ARGS.get(method, ()))
            prefix = source[line_start:token.start()]
            label_assignment = not method and not (stack and tokens[call][0] in {"[", "{"}) and any(
                re.search(rf"\.{field}\s*\+?=(?!=)", prefix) for field in TEXT_PROPERTIES)
            if label_argument or label_assignment:
                yield None, value, position


def collect_sources():
    locations = defaultdict(list)
    plurals = {}
    uncovered = []

    def add(key, plural, location):
        if key in plurals and plurals[key] != plural:
            raise ValueError(f"{location} mixes singular and plural uses of {key.source!r}")
        plurals[key] = plural
        locations[key].append(location)

    for path in gd_sources():
        relative = path.relative_to(ROOT).as_posix()
        source = path.read_text(encoding="utf-8-sig")
        for key, value, line in scan_gd(source):
            if key:
                add(key, value, f"{relative}:{line}")
            else:
                uncovered.append(f"{relative}:{line} unmarked UI literal {value!r}")
        for constant, mode in GDSCRIPT_DATA.get(relative, {}).items():
            symbols = ("ID",) if mode == "manifest" else ()
            if relative == "game/desktop/dock_items.gd":
                symbols = ("APPLICATIONS", "DIVIDER", "SPLITTER")
            for value in data_strings(gd_literal(source, constant, symbols), mode):
                add(Message(value), "", f"{relative}:{constant}")
    for path in (ROOT / name for name in JSON_DATA):
        for value in json_descriptors(json.loads(path.read_text(encoding="utf-8-sig"))):
            add(Message(value), "", path.relative_to(ROOT).as_posix())
    manifests = (ROOT / "plugins/plugins").glob("*/manifest.json")
    for path in sorted(manifests):
        if path.parent.name not in (*BUILD_PLUGINS, "tutorial"):
            continue
        manifest = json.loads(path.read_text(encoding="utf-8-sig"))
        for value in [*json_descriptors(manifest), *manifest.get("access", [])]:
            add(Message(value), "", path.relative_to(ROOT).as_posix())
    for path in sorted((ROOT / "plugins/plugins").glob("*/plugin.json")):
        manifest = json.loads(path.read_text(encoding="utf-8-sig"))
        if "native_api" in manifest:  # Downloaded packs provide their own translations.
            continue
        context = manifest["id"]
        for value in json_descriptors(manifest):
            add(Message(value, context), "", path.relative_to(ROOT).as_posix())
        if manifest.get("locations"):
            package = path.with_name(path.parent.name + ".zip")
            with ZipFile(package) as archive:
                for entry in manifest["locations"]:
                    for value in json_descriptors(json.loads(archive.read(entry))):
                        add(Message(value, context), "", f"{package.relative_to(ROOT).as_posix()}:{entry}")
    for path in sorted((ROOT / "game/assets/art/samples/addons").glob("*.zip")):
        with ZipFile(path) as archive:
            manifest = json.loads(archive.read("plugin.json"))
        for value in json_descriptors(manifest):
            add(Message(value, manifest["id"]), "", path.relative_to(ROOT).as_posix())
    for _, field, _, comment, file in stock_entries():
        if comment.strip():
            add(Message(comment.strip()), "", f"game/{file}:{field}")
    scenes = (path for parent in (ROOT / "game", ROOT / "plugins", ROOT / "extensions") for path in parent.rglob("*.tscn"))
    for path in scenes:
        relative = path.relative_to(ROOT)
        if "qa" in relative.parts or ".godot" in relative.parts or relative.parts[:3] == ("game", "plugins", "external"):
            continue
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if re.match(r'(?:text|title|tooltip_text|placeholder_text)\s*=\s*"[^"]+', line):
                uncovered.append(f"{path.relative_to(ROOT)}:{number} set scene text through L10n in its script")
    return locations, plurals, uncovered


def read_catalog(path: Path):
    """Read singular, plural, contextual and multiline entries from a UTF-8 PO file."""
    entries = {}
    for block in re.split(r"\n[ \t]*\n", path.read_text(encoding="utf-8-sig")):
        fields = {}
        active = ""
        fuzzy = False
        for raw in block.splitlines():
            line = raw.strip()
            if not line or line.startswith("#"):
                fuzzy |= bool(line.startswith("#,") and "fuzzy" in line[2:].split(","))
                fuzzy |= line.startswith("#, fuzzy")
                continue
            if line.startswith('"') and active:
                fields[active] += json.loads(line)
            else:
                active, _, value = line.partition(" ")
                fields[active] = json.loads(value.strip())
        if not fields:
            continue
        key = Message(fields.pop("msgid"), fields.pop("msgctxt", ""))
        plural = fields.pop("msgid_plural", "")
        if key in entries:
            raise ValueError(f"{path.name}: duplicate message {key}")
        if fuzzy and key.source:
            raise ValueError(f"{path.name}: review fuzzy entry {key.source!r}")
        names = [f"msgstr[{i}]" for i in range(len(fields))] if plural else ["msgstr"]
        if set(fields) != set(names):
            raise ValueError(f"{path.name}: invalid message fields for {key.source!r}")
        entries[key] = Entry(plural, tuple(fields[name] for name in names))
    return entries


def placeholders(source):
    return PRINTF.findall(source), Counter(FIELDS.findall(source)), BBCODE.findall(source)


def validate(locale, entries, sources, plurals):
    errors = []
    unchanged = set(IDENTICAL["shared"]) | set(IDENTICAL.get(locale, ()))
    for key, references in sources.items():
        if key not in entries:
            errors.append(f"{locale}: missing {key.source!r} ({references[0]})")
            continue
        entry = entries[key]
        plural = plurals[key]
        if entry.plural != plural or len(entry.values) != (LOCALES[locale] if plural else 1):
            errors.append(f"{locale}: incorrect plural forms for {key.source!r}")
            continue
        for index, value in enumerate(entry.values):
            original = plural if index else key.source
            if not value.strip():
                errors.append(f"{locale}: empty translation of {key.source!r}")
            elif placeholders(value) != placeholders(original):
                errors.append(f"{locale}: changed placeholders in {key.source!r}: {value!r}")
            elif any(marker in value and marker not in original for marker in ("⁇", "�")):
                errors.append(f"{locale}: invalid replacement character in translation of {key.source!r}")
            elif (repeat := REPEATED.search(value)) and repeat[0] not in original:
                errors.append(f"{locale}: repeated text in translation of {key.source!r}")
            elif locale != "en" and value == original and original not in unchanged:
                errors.append(f"{locale}: untranslated source text {original!r}")
    for key in entries.keys() - sources.keys():
        if key.source:
            errors.append(f"{locale}: unused entry {key.source!r}")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--messages", action="store_true", help="Extract source messages, plurals and references as JSON")
    args = parser.parse_args()
    try:
        sources, plurals, errors = collect_sources()
        if args.messages:
            print(json.dumps([{"source": key.source, "context": key.context, "plural": plurals[key],
                               "references": sources[key]} for key in sorted(sources)], ensure_ascii=False))
            return 0
        for locale in LOCALES:
            entries = read_catalog(FOLDER / f"{locale}.po")
            errors.extend(validate(locale, entries, sources, plurals))
    except (OSError, ValueError, KeyError) as problem:
        print(problem, file=sys.stderr)
        return 1
    for error in errors:
        print(error, file=sys.stderr)
    print(f"Localization: {len(sources)} source messages in {len(LOCALES)} catalogs, {len(errors)} issues")
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())

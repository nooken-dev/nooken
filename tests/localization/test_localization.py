import tempfile
import unittest
from pathlib import Path

from scripts.localization import GDSCRIPT_DATA, ROOT, Entry, Message, data_strings, read_catalog, scan_gd, validate
from scripts.ui_preview import gd_literal, stock_entries


class LocalizationCheckTest(unittest.TestCase):
    def test_sources_distinguish_copy_from_ids_and_user_data(self):
        source = '''
func build():
    U.button(row, L10n.text("Save"), save, U.PINE, U.WHITE, "check")
    U.txt(row, player_name)
    name = "SaveButton"
    label.tooltip_text = "New hint"
    Paint.input(row, "New placeholder")
    U.input(row, "provider/model-id") # l10n: verbatim model identifier format
    U.txt(row, L10n.text("Empty", &"inventory"))
    # U.txt(row, "This is a comment")
'''
        found = [(message, plural) for message, plural, _ in scan_gd(source)]
        self.assertEqual(found, [(Message("Save"), ""), (None, "New hint"),
                                 (None, "New placeholder"), (Message("Empty", "inventory"), "")])

    def test_missing_entries_and_format_changes_fail(self):
        status = Message("Opening %s at %d")
        count = Message("%d file")
        known = {status: ["game/ui/fake.gd:7"], count: ["game/ui/fake.gd:8"]}
        plurals = {status: "", count: "%d files"}
        errors = validate("pt_BR", {status: Entry("", ("Abrindo %d em %s",))}, known, plurals)
        self.assertTrue(any("changed placeholders" in error for error in errors))
        self.assertTrue(any("missing" in error for error in errors))
        self.assertEqual(validate("zh_CN", {
            status: Entry("", ("正在打开 %s，位置 %d",)),
            count: Entry("%d files", ("%d 个文件",)),
        }, known, plurals), [])

    def test_directory_placeholders_and_plugin_buttons_are_checked(self):
        source = '''
func build():
    _directory.setup(box, "Find an installed plugin", params)
    page.link(box, "Open watch", "eye", "watch")
    page.preference(box, "Wear watch", "See your activity", worn, toggle)
'''
        found = [(message, copy) for message, copy, _ in scan_gd(source)]
        self.assertEqual(found, [(None, "Find an installed plugin"), (None, "Open watch"),
                                 (None, "Wear watch"), (None, "See your activity")])

    def test_tab_tables_extract_the_label_without_its_route_or_icon(self):
        tabs = {"tray": ["Tray", "grid", "taskbar"], "power": ["Power", "power", "powersleep"]}
        self.assertEqual(list(data_strings(tabs, "first")), ["Tray", "Power"])

    def test_settings_layout_checks_visible_text_without_ids_or_icons(self):
        source = '''
    var group = MenuLayout.section(body, "Graphics quality")
    MenuLayout.link(group, "OpenVisualEffects", "Visual effects", "Tune each effect.",
        "sliders", app.open.bind("visual_effects"))
    MenuLayout.hint(group, "Changes apply immediately.")
'''
        self.assertEqual([(key, text) for key, text, _ in scan_gd(source)], [
            (None, "Graphics quality"), (None, "Visual effects"), (None, "Tune each effect."),
            (None, "Changes apply immediately."),
        ])

    def test_graphics_effects_extract_visible_fields_and_group_names(self):
        modes = GDSCRIPT_DATA["game/world/graphics_effects.gd"]
        entries = [{"id": "ripple", "label": "Ripples", "group": "Water",
                    "hint": "Animate the water.", "amount": "Height"}]
        self.assertEqual(list(data_strings(entries, modes["ENTRIES"])), ["Ripples", "Animate the water.", "Height"])
        self.assertEqual(list(data_strings(["Water"], modes["GROUPS"])), ["Water"])

    def test_graphics_tuning_extracts_nested_labels_and_hints_only(self):
        mode = GDSCRIPT_DATA["game/world/graphics_effects.gd"]["TUNING"]
        tuning = {
            "waves": [{"id": "wave_speed", "label": "Speed", "hint": "Change the wave speed.", "default": 50},
                      {"id": "wave_length", "label": "Length", "hint": "Space the crests.", "default": 50}],
            "fog": [{"id": "fog_range", "label": "Range", "hint": "Set the fog range.", "default": 50}],
        }
        self.assertEqual(list(data_strings(tuning, mode)),
                         ["Speed", "Change the wave speed.", "Length", "Space the crests.", "Range", "Set the fog range."])

    def test_graphics_tuning_has_a_stock_description_for_every_control(self):
        source = (ROOT / "game/world/graphics_effects.gd").read_text(encoding="utf-8")
        effects = gd_literal(source, "ENTRIES")
        tuning = gd_literal(source, "TUNING")
        fields = {key for section, key, _, description, _ in stock_entries()
                  if section == "preferences.graphics_effects" and description.strip()}
        ids = [entry["id"] for entry in effects]
        self.assertEqual(set(ids), tuning.keys())
        ids.extend(option["id"] for options in tuning.values() for option in options)
        self.assertCountEqual(ids, fields)

    def test_search_includes_the_visible_title_and_translated_choices_only(self):
        items = {"appearance": [["theme", "Color theme", "colour", "", ["Dark", "Light"]]],
                 "environment": [["weather0", "Weather", "sky", "", ["Clear"]]]}
        self.assertEqual(list(data_strings(items, "destinations")), ["Color theme", "Dark", "Light", "Weather"])

    def test_corrupt_repetition_in_button_labels_is_rejected(self):
        key = Message("Pin")
        errors = validate("pt_BR", {key: Entry("", ("Fixar " * 30,))}, {key: ["board.gd"]}, {key: ""})
        self.assertTrue(any("repeated text" in error for error in errors))

    def test_broken_character_substitutions_in_labels_are_rejected(self):
        key = Message("Change shortcut")
        for text in ("Alterar ⁇ atalho", "更改�快捷键"):
            errors = validate("zh_CN", {key: Entry("", (text,))}, {key: ["keys.gd"]}, {key: ""})
            self.assertTrue(any("replacement character" in error for error in errors))

    def test_action_presets_check_the_display_label(self):
        source = '\n'.join(f'U.{role}(bar, "Untranslated", run)' for role in ("primary", "secondary", "cancel", "danger"))
        self.assertEqual([(k, text) for k, text, _ in scan_gd(source)], [(None, "Untranslated")] * 4)

    def test_layout_choice_arrays_are_catalogued(self):
        source = '_choices(body, "dock_visibility", ["Reserve space", "Auto-hide"], selected, pick)'
        self.assertEqual([key for key, _, _ in scan_gd(source)], [Message("Reserve space"), Message("Auto-hide")])

    def test_window_settings_have_display_labels(self):
        source = (ROOT / "game/ui/settings/stock_settings.gd").read_text(encoding="utf-8")
        labels = gd_literal(source, "WINDOW_LABELS")
        fields = {key for section, key, *_ in stock_entries() if section in {"desktop.windows", "desktop.layout"}}
        self.assertFalse(fields - labels.keys(), "Every window setting needs a caption in the catalog")

    def test_empty_translation_fails(self):
        key = Message("Language")
        self.assertEqual(validate("pt_BR", {key: Entry("", ("",))}, {key: ["System"]}, {key: ""}),
                         ["pt_BR: empty translation of 'Language'"])

    def test_source_copy_requires_a_reviewed_shared_term(self):
        key = Message("Language")
        self.assertEqual(validate("zh_CN", {key: Entry("", ("Language",))}, {key: ["System"]}, {key: ""}),
                         ["zh_CN: untranslated source text 'Language'"])

    def test_gettext_reads_context_and_wrapped_messages(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "pt_BR.po"
            path.write_text('#: script.gd:4\nmsgctxt "weather"\nmsgid "Clear"\nmsgstr ""\n"Céu "\n"limpo"\n',
                            encoding="utf-8")
            self.assertEqual(read_catalog(path), {Message("Clear", "weather"): Entry("", ("Céu limpo",))})


if __name__ == "__main__":
    unittest.main()

"""Contract checks for the UI preview, run with python3 -m unittest tests.ui.test_ui_preview."""
import hashlib
import json
import re
import tempfile
import tomllib
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import ui_guide, ui_preview, ui_runtime_preview


class PreviewTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.stock = ui_guide.stock()

    def test_live_guide_entries_are_initial_routes(self):
        samples = ui_runtime_preview.entry_samples(ui_preview.ROOT / "scripts/ui_pixels_cases.json")
        self.assertEqual(samples["island_hud"], {"route": "settings", "args": {"category": "hud"}})
        self.assertEqual(samples["storage"]["route"], "storage")
        self.assertNotIn("bag", samples, "Opening Pockets must not dispatch a sample item action")

    def test_sample_addons_match_the_archives_used_for_installs(self):
        fixture = ui_preview.ROOT / "tests/game/fixtures/sample_addons.gd"
        entries = re.findall(r'"path": "res://([^"]+\.zip)"[^}]*?"digest": "(\w+)"', fixture.read_text(encoding="utf-8"))
        self.assertTrue(entries)
        for relative, digest in entries:
            with self.subTest(archive=relative):
                path = ui_preview.ISLAND / relative
                self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(), digest)

    def test_shortcut_titles_come_from_the_editor_in_every_scope(self):
        path = ui_preview.ISLAND / "desktop/keybindings.gd"
        titles = ui_preview.shortcut_titles(path.read_text(encoding="utf-8"))
        self.assertEqual(titles["keys"], "Keyboard shortcuts")
        self.assertEqual(titles["bag"], "Pockets")
        self.assertEqual(titles["build_reverse_rotate"], "Fine rotation")

    def test_finish_atlas_keeps_offsets_across_feature_lists(self):
        atlas = ui_preview.finish_tiles()
        self.assertEqual(atlas["columns"], 8)
        self.assertEqual(len(atlas["kinds"]), len(set(atlas["kinds"])))
        # The layout preview uses the blue toolbox from the workshop row.
        self.assertEqual(atlas["kinds"][8 * atlas["columns"] + 3], "toolbox")
        self.assertIn("display_rack", atlas["kinds"])

    def test_supported_registration_styles(self):
        code = """
const PAGE := "printer"
app.pages.merge({
    "desktop": _draw, "dock_settings": _dock,
})
app.pages.phone = _phone
app.pages["build_catalog"] = _catalog
_app.pages[PAGE] = _device
host.register_page(ID,"watch",_watch)
# app.pages.disabled = _skip
app.pages[dynamic_id] = _plugin
"""
        self.assertEqual(set(ui_preview.page_ids(code)),
                         {"desktop", "dock_settings", "phone", "build_catalog", "printer", "watch"})

    def test_new_game_screen_needs_a_preview_even_after_rebuilding(self):
        scripts = "const settingsPages={\n  audio:()=>sound()\n}\nregister('config','Stock settings')"
        ui_preview.check_routes({"stock_settings"}, {"audio"}, scripts)
        with self.assertRaisesRegex(ValueError, "new_popup"):
            ui_preview.check_routes({"stock_settings", "new_popup"}, {"audio"}, scripts)
        with self.assertRaisesRegex(ValueError, "new_tab"):
            ui_preview.check_routes({"stock_settings"}, {"audio", "new_tab"}, scripts)

    def test_screen_revision_tracks_edits_but_ignores_line_endings_and_qa(self):
        with (
            tempfile.TemporaryDirectory() as folder,
            patch.object(ui_preview, "ROOT", Path(folder)),
            patch.object(ui_preview, "ISLAND", Path(folder) / "game"),
        ):
            root = ui_preview.ISLAND
            (root / "ui").mkdir(parents=True)
            screen = root / "ui/desktop.gd"
            screen.write_bytes(b'app.pages.desktop = _desktop\n')
            plugin = Path(folder) / "plugins/snapmaker/godot/plugin.gd"
            plugin.parent.mkdir(parents=True)
            plugin.write_bytes(b'host.register_page(ID,"printer",_printer)\n')
            pages, stock = ui_preview.game_screens()
            self.assertEqual(set(pages), {"desktop", "printer"})
            screen.write_bytes(b'app.pages.desktop = _desktop\r\n')
            (root / "qa").mkdir()
            (root / "qa/test.gd").write_bytes(b'app.pages.fake = _test\n')
            self.assertEqual((pages, stock), ui_preview.game_screens())
            screen.write_bytes(b'app.pages.desktop = _desktop\nU.button(row, "Run")\n')
            self.assertNotEqual(stock, ui_preview.game_screens()[1])

    def test_every_stock_field_has_a_typed_value(self):
        expected = {}
        files = [ui_preview.ISLAND / "game.toml", *(ui_preview.ISLAND / "config.d").glob("*.toml")]
        for path in files:
            if "." not in path.stem:
                expected.update(ui_guide.flatten(tomllib.loads(ui_preview.source(path))))
        fields = {f"{section}.{key}": json.loads(raw)
                  for section, key, raw, _, _ in ui_preview.stock_entries()}
        self.assertEqual(fields, expected)
        for path, value in fields.items():
            self.assertIs(type(value), type(expected[path]), path)
        self.assertIsInstance(fields["preferences.hud_widgets.hidden"], list)

    def test_comments_and_special_characters_are_safe_and_local_files_are_skipped(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(ui_preview, "ISLAND", Path(folder)):
            root = Path(folder)
            (root / "config.d").mkdir()
            (root / "game.toml").write_text('[world]\n# A title\nname = "</script>"\n', encoding="utf8")
            (root / "game.local.toml").write_text("invalid TOML", encoding="utf8")
            (root / "config.d/ui-theme.local.toml").write_text("invalid TOML", encoding="utf8")
            rows = list(ui_preview.stock_entries())
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0][3], "A title")
            self.assertEqual(json.loads(rows[0][2]), "</script>")
            self.assertNotIn("<", ui_preview.script_json(rows))

    def test_standalone_export_embeds_game_data_and_assets(self):
        html = ui_preview.render(self.stock, standalone=True)[ui_preview.PREVIEW]
        for mode in ("dark", "light"):
            self.assertIn(ui_preview.theme_variables(self.stock, mode), html)
        self.assertIn(ui_preview.sizes_and_motion(self.stock), html)
        self.assertIn(ui_preview.embedded_asset(ui_preview.ISLAND / "assets/badges/game.svg"), html)
        self.assertIn(ui_preview.embedded_asset(ui_preview.ISLAND / "assets/art/nooken-coast.png"), html)
        self.assertNotRegex(html, r"@@[A-Z_]+@@|<!-- BAY_[A-Z_]+ -->")
        self.assertNotRegex(html, r'<script[^>]+src=|<link rel="stylesheet"')
        self.assertNotRegex(html, r"""(?:src=|url\()["']?(?:https?://|\.\./|ui-preview/)""")
        self.assertGreaterEqual(html.count("data:font/ttf;base64,"), 2)
        self.assertGreaterEqual(html.count("data:image/webp;base64,"), 3)
        self.assertGreaterEqual(html.count("data:image/jpeg;base64,"), 5)

    def test_checkout_preview_links_sources_and_generated_data(self):
        path = ui_preview.PREVIEW
        outputs = ui_preview.render(self.stock)
        html = outputs[path]
        self.assertIn('<script defer src="ui-preview/guide.js"></script>', html)
        self.assertIn('<link rel="stylesheet" href="ui-preview/guide.css">', html)
        for asset, expected in outputs.items():
            self.assertEqual(ui_preview.source(asset), expected)
        data = outputs[ui_preview.GENERATED / "game-data.js"]
        self.assertIn('"game": "../game/assets/badges/game.svg"', data)
        self.assertIn('"comets": "ui-preview/assets/moon-comets.webm"', data)
        self.assertIn('"launchIllustration": "../game/assets/art/nooken-coast.png"', data)
        self.assertIn("Warming graphics", data)
        self.assertNotRegex(data, r"data:[^;]+;base64,")
        self.assertIn("data:image/jpeg;base64,", outputs[ui_preview.GENERATED / "sample-photos.js"])
        self.assertIn('<template id="sink-template">', html)
        self.assertNotRegex(html, r"<style>|<script>|data:.*;base64,|@@[A-Z_]+@@|<!-- BAY_[A-Z_]+ -->")
        self.assertNotIn("<iframe", html)
        self.assertNotIn("<select", ui_preview.source(ui_preview.SOURCE / "guide.js"))

    def test_clearline_brings_the_bar_hud_from_its_own_manifest(self):
        font_url = lambda path: path.name
        sample, styles, license_text = ui_preview.interface_sample(self.stock, font_url, "clearline")
        manifest = json.loads(ui_preview.source(ui_preview.ROOT / "plugins/clearline/plugin.json"))
        self.assertEqual(manifest["id"], "qvmarketing.clearline")
        self.assertEqual(sample["name"], "Clearline")
        self.assertEqual(sample["colors"], manifest["host_theme"]["colors"])
        self.assertEqual(sample["layout"]["hud"]["style"], "bars")
        self.assertIn('body[data-interface-theme="clearline"]{', styles)
        self.assertIn('body[data-interface-theme="clearline"].dark{', styles)
        self.assertIn("--bars-surface:", styles)
        self.assertIn("Hanken Grotesk", license_text)
        bars = ui_preview.bars_data(self.stock)
        self.assertEqual(bars["sizes"], self.stock["bars"])
        self.assertTrue(bars["titles"] and bars["apps"])

if __name__ == "__main__":
    unittest.main()

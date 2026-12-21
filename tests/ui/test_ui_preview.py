"""Contract checks for the standalone UI, run with python3 -m unittest tests.ui.test_ui_preview."""
import json
import tempfile
import tomllib
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import ui_guide, ui_preview


class PreviewTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.stock = ui_guide.stock()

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

    def test_preview_embeds_game_data_and_assets(self):
        html = ui_preview.render(self.stock)
        for mode in ("dark", "light"):
            self.assertIn(ui_preview.theme_variables(self.stock, mode), html)
        self.assertIn(ui_preview.sizes_and_motion(self.stock), html)
        self.assertIn(ui_preview.asset(ui_preview.ISLAND / "assets/badges/game.svg"), html)
        self.assertNotRegex(html, r"@@[A-Z_]+@@|/\* BAY_[A-Z_]+ \*/")
        self.assertNotRegex(html, r"""(?:src=|url\()["']?https?://""")
        self.assertGreaterEqual(html.count("data:font/ttf;base64,"), 2)
        self.assertGreaterEqual(html.count("data:image/webp;base64,"), 3)
        self.assertGreaterEqual(html.count("data:image/jpeg;base64,"), 5)

    def test_guide_is_part_of_the_single_offline_preview(self):
        docs = ui_preview.PREVIEW.parent
        self.assertEqual(list(docs.glob("ui-*.html")), [ui_preview.PREVIEW])
        html = ui_preview.source(ui_preview.PREVIEW)
        self.assertIn(ui_preview.source(ui_preview.SOURCE / "guide.js"), html)
        self.assertIn(ui_preview.source(ui_preview.SOURCE / "guide.css"), html)
        self.assertNotIn("<iframe", html)
        self.assertNotIn("<select", ui_preview.source(ui_preview.SOURCE / "guide.js"))
        self.assertNotIn('src="../../game/', html)


if __name__ == "__main__":
    unittest.main()

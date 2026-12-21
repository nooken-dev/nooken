"""Run with python3 -m unittest tests.ui.test_ui_pixels_review."""

import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from scripts import ui_pixels_review as review


class TextMeasurementsTests(unittest.TestCase):
    def test_clipped_buttons_do_not_count_as_visible_affordances(self):
        details = {"visible_controls": [
            {"type": "Button", "text": "Continue", "fully_visible": True},
            {"type": "Button", "text": "Done", "pixel_rect": [0, 600, 60, 25],
             "clipped_pixel_rect": [0, 600, 60, 2]},
        ]}
        scored = review.review(details, "native", [1000, 654], {}, "captures/results.json")
        self.assertEqual(scored["affordance"]["score"], 2)
        self.assertIn("1 of 1 controls in view", scored["affordance"]["observation"])
        self.assertIn("One other control", scored["affordance"]["observation"])

    def test_static_screen_gets_a_legibility_score_without_controls(self):
        details = {"text_runs": [{"text": "Loading island", "font": {"size": "20px", "font_px": 12.5}}]}
        scored = review.review(details, "guide", [1000, 654], {}, "startup/results.json")
        self.assertEqual(scored["legibility"]["score"], 2)
        self.assertIn("visible text", scored["legibility"]["observation"])

    def test_unique_literal_matches_preserve_bounds_and_observed_fonts(self):
        native_font = {"font_family": "Nunito ExtraLight", "font_size": 20, "font_weight": 900}
        guide_font = {"family": "Nunito, sans-serif", "size": "20px", "font_px": 12,
                      "weight": "900", "line_height": "25px"}
        native = {"canvas_scale": [0.6, 0.625], "visible_controls": [
            {"type": "Label", "text": "Cafe\u0301\n menu", "pixel_rect": [10, 22, 246, 40],
             "clipped_pixel_rect": [10, 22, 200, 40], **native_font},
            {"type": "Label", "text": "Save"},
            {"type": "Button", "text": "Save"},
            {"type": "Label", "text": "Undo"},
            {"type": "LineEdit", "text": "Draft value"},
            {"type": "Label", "text": "Hidden", "visible": False},
            {"type": "RichTextLabel", "text": "[b]Mixed[/b] weights", "rendered_text": "Mixed weights",
             "uniform_font": False, **native_font},
            {"type": "RichTextLabel", "text": "Plain rich text", "rendered_text": "Plain rich text",
             "uniform_font": True, **native_font},
            {"type": "RichTextLabel", "text": "Legacy rich text"},
        ]}
        guide = {"text_runs": [
            {"text": "Caf\u00e9 menu", "rect": [10, 23, 70, 13], "visible_rect": [10, 23, 68, 13],
             "font": guide_font, "text_color": "rgb(22, 44, 55)"},
            {"text": "Save"}, {"text": "undo"}, {"text": "Draft value"}, {"text": "Hidden"},
            {"text": "Mixed weights", "font": guide_font},
            {"text": "Plain rich text", "font": guide_font},
            {"text": "Legacy rich text"},
        ]}

        result = review.text_comparison(native, guide)
        self.assertEqual(result["status"], "measured")
        self.assertEqual(result["coverage"], {"native": {"runs": 6, "unmatched": 3},
                                               "guide": {"runs": 8, "unmatched": 5}})
        caption, mixed, plain = result["matches"]
        self.assertEqual([match["text"] for match in result["matches"]],
                         ["Caf\u00e9 menu", "Mixed weights", "Plain rich text"])
        self.assertEqual(caption["native"]["text"], "Cafe\u0301\n menu")
        self.assertEqual(caption["native"]["control_rect_px"], [10, 22, 246, 40])
        self.assertEqual(caption["native"]["visible_control_rect_px"], [10, 22, 200, 40])
        self.assertEqual(caption["guide"]["text_range_rect_px"], [10, 23, 70, 13])
        self.assertEqual(caption["guide"]["visible_text_range_rect_px"], [10, 23, 68, 13])
        self.assertEqual(caption["guide"]["text_color"], "rgb(22, 44, 55)")
        self.assertEqual(caption["guide"]["font"]["line_height"], "25px")
        self.assertEqual(caption["native"]["font"]["physical_px"], 12.5)
        self.assertEqual(caption["font_size_delta_px"], -0.5)
        self.assertNotIn("rect_delta", caption)
        self.assertIsNone(mixed["native"]["font"])
        self.assertIsNone(mixed["font_size_delta_px"])
        self.assertEqual(plain["font_size_delta_px"], -0.5)

    def test_available_empty_stream_and_unmeasured_physical_font_are_distinct(self):
        native = {"visible_controls": [{"type": "Label", "text": "A note", "font_size": 20}]}
        empty = review.text_comparison(native, {"text_runs": []})
        self.assertEqual(empty["status"], "unmatched")
        self.assertEqual(empty["coverage"], {"native": {"runs": 1, "unmatched": 1},
                                              "guide": {"runs": 0, "unmatched": 0}})
        guide = {"text_runs": [{"text": "A note", "font": {"size": "20px", "font_px": 20}}]}
        match, = review.text_comparison(native, guide)["matches"]
        self.assertEqual(match["native"]["font"]["logical_px"], 20)
        self.assertIsNone(match["native"]["font"]["physical_px"])
        self.assertIsNone(match["font_size_delta_px"])

    def test_legacy_indexes_keep_control_measurements_with_text_coverage_unavailable(self):
        native = {"visible_controls": [{"type": "Button", "text": "Save", "pixel_rect": [0, 0, 10, 10]}]}
        guide = {"controls": [{"label": "Save", "rect": [0, 0, 10, 10]}]}
        with TemporaryDirectory() as directory:
            root = Path(directory)
            for surface, details in (("native", native), ("guide", guide)):
                index = root / "1000x654" / "light" / surface / "results.json"
                index.parent.mkdir(parents=True)
                index.write_text(json.dumps({"cases": [{"id": "sample", "status": "captured", "details": details}]}),
                                 encoding="utf-8")
            _, styles = review.analyze(root, {"cases": [{"id": "sample"}]})
        case, = styles["cases"]
        self.assertEqual(case["controls"][0]["label"], "Save")
        self.assertEqual(case["text"], {"status": "unavailable", "matches": [], "coverage": {
            "native": {"runs": 1, "unmatched": None}, "guide": {"runs": None, "unmatched": None}}})

    def test_web_game_uses_godot_fonts_and_physical_control_bounds(self):
        button = {"type": "Button", "text": "Save", "pixel_rect": [12, 20, 74, 32],
                  "font_family": "Nunito", "font_size": 20, "font_weight": 900}
        native = {"visible_controls": [button], "canvas_scale": [0.625, 0.625]}
        web = {"control_backend": "godot", "visible_controls": [
            {**button, "pixel_rect": [13, 20, 74, 32], "painted_font_size": 12.5}
        ]}

        control, = review.style_comparison(native, web)
        text, = review.text_comparison(native, web)["matches"]
        self.assertEqual(control["rect_delta"], [1, 0, 0, 0])
        self.assertEqual(control["guide_font"], control["native_font"])
        self.assertEqual(text["guide"]["control_rect_px"], [13, 20, 74, 32])
        self.assertEqual(text["font_size_delta_px"], 0)

    def test_web_game_pairs_field_text_and_repeated_labels_with_distinct_bounds(self):
        button = {"type": "Button", "text": "Open", "font_size": 16, "font_weight": 900}
        first = {**button, "pixel_rect": [10, 20, 80, 26]}
        second = {**button, "pixel_rect": [10, 60, 80, 26]}
        ambiguous = {**button, "pixel_rect": [110, 60, 80, 26]}
        field = {"type": "LineEdit", "text": "", "placeholder": "Name the island", "font_size": 18}
        note = {"type": "TextEdit", "text": "Ferry departs at seven.", "font_size": 16}
        secret = {**field, "text": "demo secret", "text_redacted": True}
        native = {"canvas_scale": [1, 1],
                  "visible_controls": [first, second, ambiguous, ambiguous, field, note, secret]}
        guide = {"control_backend": "godot", "canvas_scale": [1, 1],
                 "visible_controls": [ambiguous, {**second, "font_size": 18}, field, first, note, secret]}

        result = review.text_comparison(native, guide)
        self.assertEqual(result["coverage"], {"native": {"runs": 6, "unmatched": 2},
                                              "guide": {"runs": 5, "unmatched": 1}})
        self.assertEqual([row["text"] for row in result["matches"]],
                         ["Ferry departs at seven.", "Name the island", "Open", "Open"])
        self.assertEqual([row["font_size_delta_px"] for row in result["matches"]], [0, 0, 0, 2])

    def test_compares_active_states_and_scroll_of_unambiguous_shared_controls(self):
        toggle = {"type": "Button", "name": "toggle", "selected": False, "checked": True,
                  "hovered": False, "focused": False}
        repeated = {"type": "Button", "name": "Apply", "disabled": True}
        scroll = {"type": "ScrollContainer", "name": "List", "scroll_x": 0, "scroll_y": 266}
        native = {"visible_controls": [toggle, repeated, repeated], "controls": {"List": scroll}}
        guide = {"visible_controls": [{**toggle, "hovered": True}, repeated],
                 "controls": {"List": {**scroll, "scroll_y": 959}}}

        self.assertEqual(review.state_comparison(native, guide), [
            {"control": "List", "state": "scroll_y", "native": 266, "guide": 959, "matches": False},
            {"control": "toggle", "state": "hovered", "native": False, "guide": True, "matches": False},
            {"control": "toggle", "state": "checked", "native": True, "guide": True, "matches": True},
        ])


if __name__ == "__main__":
    unittest.main()

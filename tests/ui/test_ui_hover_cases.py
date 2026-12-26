"""Run with python -m unittest tests.ui.test_ui_hover_cases."""

from copy import deepcopy
from types import SimpleNamespace
import unittest

from scripts import ui_hover_cases as hover


def button(name, **fields):
    return {"name": name, "disabled": False, "hovered": False, "draw_mode": 0,
            "visible": True, "fully_visible": True, "pixel_rect": [8, 12, 80, 32],
            "clipped_pixel_rect": [8, 12, 80, 32], **fields}


class HoverCasesTests(unittest.TestCase):
    def generate(self, controls, *, native=None, **details):
        source = {"id": "editor", "native": {"page": "editor", **(native or {})}}
        index = {"cases": [{"id": "editor", "status": "captured",
                            "details": {"mode": "editor", "visible_controls": controls, **details}}]}
        original = deepcopy(index)
        args = SimpleNamespace(case=None, target=None, hover_ms=0, limit=None, one_per_target=False)
        manifest, coverage = hover.build({"cases": [source]}, index, args)
        self.assertEqual(index, original)
        return {row["native"]["steps"][-1]["target"]: row["native"] for row in manifest["cases"]}, coverage

    def test_width_samples_allow_hover_only_after_the_editor_has_opened(self):
        cases, _ = self.generate([button("Done")], native={"hud_width_phase": "settled"})
        self.assertEqual(cases["Done"]["hud_width_phase"], "settled")
        for elapsed in (0, 65):
            cases, report = self.generate([button("Done")], native={"hud_width_phase": elapsed})
            self.assertFalse(cases)
            self.assertEqual(report["excluded_cases"], {"editor": "separate_layout_gate"})

    def test_only_buttons_strictly_below_a_modal_are_excluded(self):
        cases, coverage = self.generate([
            button("Below", canvas_layer=8),
            button("Dialog", canvas_layer=9),
            button("Overlapping", canvas_layer=9),
            button("Above", canvas_layer=10),
            button("Unknown"),
        ], modal_input_layer=9)
        self.assertEqual(set(cases), {"Dialog", "Overlapping", "Above", "Unknown"})
        self.assertEqual(coverage["excluded_buttons"], {"behind_modal": 1})
        # Even a coincident rectangle must still pass the actual mouse test.
        self.assertEqual(cases["Overlapping"]["steps"][-1]["action"], "hover")
        self.assertIs(cases["Overlapping"]["assertions"][0]["expect"]["hovered"], True)

    def test_disabled_preview_tree_is_distinct_from_a_disabled_button(self):
        cases, coverage = self.generate([
            button("Preview", mouse_disabled_by_tree=True),
            button("Inactive", disabled=True),
            button("Enabled", mouse_disabled_by_tree=False),
        ])
        self.assertEqual(set(cases), {"Enabled"})
        self.assertEqual(coverage["excluded_buttons"], {"disabled": 1, "mouse_disabled_by_tree": 1})

    def test_unknown_input_metadata_does_not_suppress_probes(self):
        for metadata in ({}, {"modal_input_layer": True}, {"modal_input_layer": "9"}):
            with self.subTest(metadata=metadata):
                cases, coverage = self.generate([
                    button("Legacy"), button("Lower", canvas_layer=0, mouse_disabled_by_tree="false")
                ], **metadata)
                self.assertEqual(set(cases), {"Legacy", "Lower"})
                self.assertEqual(coverage["excluded_buttons"], {})

    def test_one_per_target_uses_shortest_eligible_journey_and_preserves_gates(self):
        manifest = {"cases": [
            {"id": "from-search", "native": {"page": "settings", "steps": [{"action": "wait", "ms": 300}]}},
            {"id": "direct", "native": {"page": "settings", "assertions": [
                {"target": "Header", "expect": {"text": "Audio"}}]}},
        ]}
        index = {"cases": [
            {"id": "from-search", "status": "captured", "details": {"mode": "settings",
             "visible_controls": [button("Back"), button("Open")]}},
            {"id": "direct", "status": "captured", "details": {"mode": "settings",
             "visible_controls": [button("Back"), button("Open", disabled=True)]}},
        ]}
        args = SimpleNamespace(case=None, target=None, hover_ms=0, limit=None, one_per_target=True)
        variants, report = hover.build(manifest, index, args)
        self.assertEqual([(row["source"], row["target"]) for row in report["cases"]],
                         [("direct", "Back"), ("from-search", "Open")])
        self.assertEqual(report["excluded_buttons"], {"already_sampled": 1, "disabled": 1})
        self.assertEqual(variants["cases"][0]["native"]["steps"][0]["expect"], {"text": "Audio"})
        args.one_per_target = False
        self.assertEqual(hover.build(manifest, index, args)[1]["generated"], 3)
        self.assertEqual(manifest["cases"][0]["id"], "from-search")

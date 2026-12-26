"""Run with python3 -m unittest tests.ui.test_ui_pixels_report."""

from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from PIL import Image

from scripts import ui_pixels_report as report
from scripts.ui_pixels import DEFAULT_CASES, capture_environment, read_cases


class CaptureEnvironmentTests(unittest.TestCase):
    def test_last_window_uses_a_disposable_noninteractive_shell(self):
        with TemporaryDirectory() as directory:
            work = Path(directory)
            config = work / "user" / "kitty.conf"
            config.parent.mkdir()
            config.write_text("confirm_os_window_close 1\n")
            args = SimpleNamespace(project=work, compositor_library=None, vulkan_icd=None, drm_device=None)
            with patch.dict("os.environ", {"KITTY_CONFIG_DIRECTORY": str(config.parent)}):
                env = capture_environment(work, args)
            self.assertEqual(config.read_text(), "confirm_os_window_close 1\n")
            isolated = Path(env["KITTY_CONFIG_DIRECTORY"])
            self.assertEqual(isolated, Path(env["XDG_CONFIG_HOME"]) / "kitty")
            self.assertEqual((isolated / "kitty.conf").read_text(), "confirm_os_window_close 0\n")


class PixelReportTests(unittest.TestCase):
    def setUp(self):
        workspace = TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.root = Path(workspace.name)
        self.viewport = (9, 6)
        self.matte = "#35424a"
        self.case = {"id": "settings", "native": {"page": "settings"}, "web": {"route": "settings"}}
        self.manifest = {"matte": self.matte, "viewports": [list(self.viewport)], "cases": [self.case]}
        self.image = Image.new("RGBA", self.viewport, self.matte)
        self.image.putpixel((1, 2), (255, 0, 0, 255))

    def test_capture_manifest_is_reportable_before_launch(self):
        self.assertTrue(read_cases(DEFAULT_CASES, [])["cases"])
        self.case["native"] = {"skip_reason": "Requires a preview-only component."}
        path = self.root / "cases.json"
        path.write_text(json.dumps(self.manifest), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "boundary reason"):
            read_cases(path, [])
        self.case["boundary"] = self.case["native"]["skip_reason"]
        path.write_text(json.dumps(self.manifest), encoding="utf-8")
        self.assertEqual(read_cases(path, ["settings"])["cases"], [self.case])

    def capture(self, appearance, source, image=None, *, root=None, **data):
        directory = (root or self.root) / "9x6" / appearance / source
        directory.mkdir(parents=True, exist_ok=True)
        file = "settings.png"
        if image is not None:
            image.save(directory / file)
        index = {
            "viewport": list(self.viewport),
            "appearance": appearance,
            "matte": self.matte,
            "cases": [{"id": "settings", "status": "captured", "path": file, "details": {"sample": True}}],
        }
        index.update(data)
        (directory / "results.json").write_text(json.dumps(index), encoding="utf8")
        return directory

    def matching_pair(self, appearance):
        self.capture(appearance, "native", self.image)
        self.capture(appearance, "guide", self.image.convert("RGB"))

    def baseline(self):
        directory = self.root / "previous"
        directory.mkdir()
        (directory / "cases.json").write_text(json.dumps(self.manifest), encoding="utf8")
        return directory

    def test_exact_match_and_strict_cli(self):
        for appearance in report.APPEARANCES:
            self.matching_pair(appearance)
        manifest_path = self.root / "cases.json"
        manifest_path.write_text(json.dumps(self.manifest), encoding="utf8")
        args = ["--cases", str(manifest_path), "--out", str(self.root), "--strict"]
        with redirect_stdout(StringIO()):
            self.assertEqual(report.main(args), 0)
        result = json.loads((self.root / "results.json").read_text(encoding="utf8"))
        self.assertEqual(result["summary"]["exact"], 2)
        self.assertNotIn("baseline", result)
        row = result["cases"][0]
        self.assertEqual(row["comparison"]["changed_pixels"], 0)
        self.assertIsNone(row["comparison"]["bounds"])
        self.assertEqual(row["native"]["details"], {"sample": True})
        self.assertEqual(row["reviews"]["guide"]["status"], "unreviewed")
        html = (self.root / "report.html").read_text(encoding="utf8")
        self.assertIn('src="9x6/light/native/settings.png"', html)
        self.assertIn("pointermove", html)
        self.assertIn("Unreviewed", html)
        self.capture("dark", "guide", Image.new("RGB", self.viewport, self.matte))
        with redirect_stdout(StringIO()):
            self.assertEqual(report.main(args), 1)

    def test_one_alpha_pixel_has_exact_bounds_and_a_visible_diff(self):
        other = self.image.copy()
        other.putpixel((1, 2), (255, 0, 0, 254))
        self.capture("light", "native", self.image)
        self.capture("light", "guide", other)
        result = report.collect_results(self.manifest, self.root)
        row = result["cases"][0]
        self.assertEqual(row["status"], "different")
        comparison = row["comparison"]
        self.assertEqual(comparison["changed_pixels"], 1)
        self.assertEqual(comparison["channel_error"], {"one_to_three": 1, "four_or_more": 0, "maximum": 1})
        self.assertEqual(comparison["total_pixels"], 54)
        self.assertEqual(comparison["bounds"], [1, 2, 2, 3])
        self.assertEqual(comparison["non_matte_pixels"], {"native": 1, "guide": 1})
        with Image.open(self.root / comparison["diff"]) as diff:
            self.assertEqual(diff.size, self.viewport)
            self.assertEqual(diff.getpixel((1, 2)), (255, 47, 168))
            self.assertNotEqual(diff.getpixel((0, 0)), (255, 47, 168))

    def test_missing_index_and_wrong_dimensions_get_no_comparison(self):
        self.capture("light", "native", self.image)
        self.capture("light", "guide", Image.new("RGB", (8, 6), self.matte))
        self.capture("dark", "native", error="The Wayland window failed to start")
        result = report.collect_results(self.manifest, self.root)
        light, dark = result["cases"]
        self.assertEqual(light["status"], "dimension-mismatch")
        self.assertEqual(light["guide"]["size"], [8, 6])
        self.assertEqual(dark["status"], "missing")
        self.assertEqual(dark["guide"]["status"], "missing")
        self.assertEqual(dark["native"]["reason"], "The Wayland window failed to start")
        self.assertNotIn("comparison", light)
        self.assertNotIn("comparison", dark)
        self.assertFalse(report.strict_pass(result))

    def test_matte_only_and_malformed_captures_cannot_pass_strict(self):
        image = Image.new("RGB", self.viewport, self.matte)
        self.capture("light", "native", image)
        self.capture("light", "guide", image)
        self.matching_pair("dark")
        (self.root / "9x6/dark/guide/settings.png").write_bytes(b"broken PNG")
        result = report.collect_results(self.manifest, self.root)
        light, dark = result["cases"]
        self.assertEqual(light["status"], "matte-only")
        self.assertEqual(light["comparison"]["changed_pixels"], 0)
        self.assertEqual(dark["status"], "malformed")
        self.assertNotIn("comparison", dark)
        self.assertFalse(report.strict_pass(result))

    def test_baseline_uses_identical_decoded_game_pixels_and_preserves_originals(self):
        baseline = self.baseline()
        before = self.image.copy()
        before.putpixel((2, 1), (120, 0, 255, 254))
        before.putpixel((4, 3), (120, 0, 255, 254))
        for appearance in report.APPEARANCES:
            self.matching_pair(appearance)
            self.capture(appearance, "native", self.image.convert("RGB"), root=baseline)
            self.capture(appearance, "guide", before, root=baseline)
        args = ["--cases", str(baseline / "cases.json"), "--out", str(self.root), "--baseline", str(baseline), "--strict"]
        with redirect_stdout(StringIO()):
            self.assertEqual(report.main(args), 0)
        result = json.loads((self.root / "results.json").read_text(encoding="utf8"))
        self.assertEqual(result["summary"]["exact"], 2)
        self.assertEqual(result["baseline"]["controlled_deltas"], 2)
        previous = result["cases"][0]["baseline"]
        self.assertEqual(previous["game_guide_delta"], {"before_changed_pixels": 2, "after_changed_pixels": 0,
                         "changed_pixels_delta": -2, "native_changed_pixels": 0, "controlled": True, "limits": []})
        self.assertEqual(previous["guide_change"]["bounds"], [2, 1, 5, 4])
        archived = self.root / previous["guide"]["path"]
        self.assertEqual(archived.read_bytes(), (baseline / "9x6/light/guide/settings.png").read_bytes())
        with Image.open(self.root / previous["guide_change"]["diff"]) as diff:
            self.assertEqual(diff.getpixel((2, 1)), (255, 47, 168))
        html = (self.root / "report.html").read_text(encoding="utf8")
        self.assertIn('src="9x6/light/baseline/guide/settings.png"', html)
        self.assertIn('data-reveal="Guide after" data-background="Guide before"', html)
        self.assertIn('data-reveal="Game after" data-background="Game before"', html)

    def test_baseline_deltas_are_observational_when_game_or_fixtures_change(self):
        baseline = self.baseline()
        changed_game = self.image.copy()
        changed_game.putpixel((1, 2), (255, 0, 0, 254))
        for appearance in report.APPEARANCES:
            self.matching_pair(appearance)
        self.capture("light", "native", self.image, root=baseline)
        self.capture("light", "guide", self.image, root=baseline, clock="different time")
        self.capture("dark", "native", changed_game, root=baseline)
        self.capture("dark", "guide", self.image, root=baseline)
        result = report.collect_results(self.manifest, self.root, baseline_path=baseline)
        light, dark = (row["baseline"]["game_guide_delta"] for row in result["cases"])
        self.assertEqual(light["native_changed_pixels"], 0)
        self.assertEqual(light["limits"], ["Guide capture clocks differ between runs"])
        self.assertEqual(dark["native_changed_pixels"], 1)
        self.assertEqual(dark["changed_pixels_delta"], -1)
        self.assertFalse(light["controlled"])
        self.assertFalse(dark["controlled"])
        self.assertTrue(report.strict_pass(result))
        self.assertIn("Observed delta -1", report.render_report(result))

    def test_baseline_rejects_capture_paths_outside_the_source_folder(self):
        baseline = self.baseline()
        for appearance in report.APPEARANCES:
            self.matching_pair(appearance)
        self.capture("light", "native", self.image, root=baseline)
        self.capture("light", "guide", root=baseline,
                     cases=[{"id": "settings", "status": "captured", "path": "../untrusted.png"}])
        self.image.save(baseline / "9x6/light/untrusted.png")
        result = report.collect_results(self.manifest, self.root, baseline_path=baseline)
        prior = result["cases"][0]["baseline"]
        self.assertEqual(prior["guide"]["status"], "malformed")
        self.assertNotIn("path", prior["guide"])
        self.assertNotIn("guide_change", prior)
        self.assertNotIn("game_guide_delta", prior)
        self.assertTrue(report.strict_pass(result))

    def test_baseline_layout_deltas_require_verified_matching_frames(self):
        baseline = self.baseline()
        legacy = {"controls": [{"label": "Replay window layout"}]}
        for root in (self.root, baseline):
            for appearance in report.APPEARANCES:
                self.capture(appearance, "native", self.image, root=root)
                self.capture(appearance, "guide", self.image, root=root,
                             cases=[{"id": "settings", "status": "captured", "path": "settings.png", "details": legacy}])
        result = report.collect_results(self.manifest, self.root, baseline_path=baseline)
        delta = result["cases"][0]["baseline"]["game_guide_delta"]
        self.assertFalse(delta["controlled"])
        self.assertEqual(delta["limits"], ["The guide animation phase was not verified in both captures"])
        self.assertTrue(report.strict_pass(result))

        selector = ".layout .window"
        self.case["web"]["settled"] = [selector]
        (baseline / "cases.json").write_text(json.dumps(self.manifest), encoding="utf8")
        for root, rects in ((self.root, [[2, 2, 4, 2]]), (baseline, [[1, 2, 4, 2]])):
            for appearance in report.APPEARANCES:
                markers = rects if appearance == "light" or root == self.root else rects * 2
                frame = {"mode": "settled", "active_animations": 0, "stable": True, "markers": {selector: markers}}
                self.capture(appearance, "guide", self.image, root=root,
                             cases=[{"id": "settings", "status": "captured", "path": "settings.png", "details": {"frame": frame}}])
        result = report.collect_results(self.manifest, self.root, baseline_path=baseline)
        light, dark = (row["baseline"]["game_guide_delta"] for row in result["cases"])
        self.assertTrue(light["controlled"], "The frame can match through a layout change")
        self.assertFalse(dark["controlled"])
        self.assertEqual(dark["limits"], ["The guide settled-frame markers differ between runs"])

    def test_baseline_marks_timed_motion_observational(self):
        self.case["web"]["settle_ms"] = 0
        reason = report.baseline_frame_limit(self.case, self.case, {}, {})
        self.assertEqual(reason, "The guide captures sampled live motion without a verified matching phase")

    def test_baseline_checks_native_window_layout_phase(self):
        self.case["native"]["settled_layout"] = "dwindle"
        frame = {"frame": {"mode": "settled", "stable": True, "layout": "dwindle",
                           "active_animations": 0, "windows_in_final_layout": 4}}
        self.assertIsNone(report.native_frame_limit(self.case, self.case, frame, frame))
        self.assertEqual(report.native_frame_limit(self.case, self.case, {}, frame),
                         "The native layout phase was not verified in both captures")

    def test_expected_boundary_and_evidence_backed_review(self):
        self.case.pop("web")
        self.case["boundary"] = "This state requires a native file chooser."
        for appearance in report.APPEARANCES:
            self.capture(appearance, "native", self.image)
        observation = {"score": 1, "observation": "The title wraps.", "evidence": "Screenshot at (1, 2) <top>"}
        entry = {"id": "settings", "viewport": [9, 6], "appearance": "light", "surface": "native",
                 "criteria": {"layout": observation}}
        path = self.root / "review.json"
        path.write_text(json.dumps({"reviews": [entry]}), encoding="utf8")
        result = report.collect_results(self.manifest, self.root, review_path=path)
        row = result["cases"][0]
        self.assertEqual(row["status"], "expected-unpaired")
        self.assertEqual(row["guide"]["status"], "unrequested")
        self.assertEqual(row["reviews"]["native"], {"status": "partial", "criteria": {"layout": observation}})
        self.assertEqual(row["reviews"]["guide"]["status"], "unreviewed")
        self.assertIn("&lt;top&gt;", report.render_report(result))
        self.assertFalse(report.strict_pass(result), "One-sided evidence alone cannot establish pixel parity")
        (self.root / "9x6/dark/native/settings.png").unlink()
        result = report.collect_results(self.manifest, self.root, review_path=path)
        self.assertEqual(result["cases"][1]["status"], "expected-unpaired")
        self.assertEqual(result["cases"][1]["native"]["status"], "missing")
        self.assertFalse(report.strict_pass(result))

    def test_complete_matrix_requires_a_counterpart_for_every_case(self):
        result = {"cases": [{"status": "exact"}, {"status": "expected-unpaired"}], "source_issues": []}
        self.assertTrue(report.strict_pass(result))
        self.assertFalse(report.strict_pass(result, require_counterparts=True))
        result["cases"][1]["status"] = "exact"
        self.assertTrue(report.strict_pass(result, require_counterparts=True))

    def test_single_appearance_matrix_does_not_require_the_other_appearance(self):
        self.manifest["appearances"] = ["dark"]
        self.capture("dark", "native", self.image)
        self.capture("dark", "guide", self.image)
        result = report.collect_results(self.manifest, self.root)
        self.assertEqual([row["appearance"] for row in result["cases"]], ["dark"])
        self.assertTrue(report.strict_pass(result, require_counterparts=True))


if __name__ == "__main__":
    unittest.main()

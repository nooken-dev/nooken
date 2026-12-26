from io import BytesIO
import unittest
from unittest.mock import patch

from PIL import Image

from scripts.ui_runtime_capture import GameInput, Input, check_window_feeds


class HoverTests(unittest.TestCase):
    def test_visible_hover_does_not_move_nested_scroll_containers(self):
        driver = GameInput(None)
        control = {"name": "Refresh", "fully_visible": True, "clipped_pixel_rect": [20, 90, 40, 40]}
        with patch.object(driver, "state", return_value={"controls": [control]}), patch.object(driver, "prepare") as reveal:
            self.assertEqual(driver._target("Refresh", "hover"), (40, 110))
            reveal.assert_not_called()
            control["fully_visible"] = False
            reveal.return_value = {"controls": [{**control, "clipped_pixel_rect": [20, 50, 40, 40]}]}
            self.assertEqual(driver._target("Refresh", "hover"), (40, 70))
            reveal.assert_called_once_with("reveal", "Refresh")


class WindowTests(unittest.TestCase):
    @staticmethod
    def snapshot(events, hud):
        return {"window_events": events, "controls": [{"name": "HudPockets", "visible": hud}]}

    def test_open_waits_for_the_first_client_frame_and_the_hud(self):
        driver = GameInput(None)
        snapshots = [self.snapshot([], True), self.snapshot(["launch"], True),
                     self.snapshot(["launch", "frame"], True), self.snapshot(["launch", "frame"], False)]
        with patch.object(driver, "state", side_effect=snapshots), patch.object(driver, "settle") as paint:
            self.assertEqual(driver.wait_for_window(closed=False), snapshots[-1])
        self.assertEqual(paint.call_count, len(snapshots) - 1)

    def test_close_waits_for_the_island_to_return(self):
        driver = GameInput(None)
        snapshots = [self.snapshot(["launch", "frame"], False), self.snapshot(["launch", "frame", "close"], False),
                     self.snapshot(["launch", "frame", "close"], True)]
        with patch.object(driver, "state", side_effect=snapshots), patch.object(driver, "settle") as paint:
            self.assertEqual(driver.wait_for_window(closed=True), snapshots[-1])
        self.assertEqual(paint.call_count, len(snapshots) - 1)

    def test_missing_frame_is_an_error_even_if_the_hud_is_visible(self):
        driver = GameInput(None)
        with patch.object(driver, "state", return_value=self.snapshot(["launch", "close"], True)):
            with self.assertRaisesRegex(ValueError, "Unexpected window events"):
                driver.wait_for_window(closed=True)

    def test_ignored_shortcut_has_a_deadline(self):
        driver = GameInput(None)
        with patch.object(driver, "state", return_value=self.snapshot([], True)), patch("time.monotonic", side_effect=[0, 46]):
            with self.assertRaisesRegex(ValueError, "Timed out"):
                driver.wait_for_window(closed=False)


class WindowFeedTests(unittest.TestCase):
    def setUp(self):
        self.tiles = {"map": [0, 0, 32, 24], "camera": [0, 24, 32, 24]}
        self.image = Image.new("RGB", (32, 48), "black")
        for top in (0, 24):
            self.image.paste("white", (2, top + 2, 30, top + 22))
        self.image.putpixel((16, 12), (0, 255, 0))

    def capture(self):
        data = BytesIO()
        self.image.save(data, "PNG")
        return data.getvalue()

    def test_a_window_border_does_not_count_as_a_camera_frame(self):
        with self.assertRaisesRegex(ValueError, "camera.*blank"):
            check_window_feeds(self.capture(), self.tiles)

    def test_both_tiles_need_visible_content(self):
        self.image.putpixel((16, 36), (0, 0, 255))
        check_window_feeds(self.capture(), self.tiles)
        self.image.paste("white", (0, 0, 32, 24))
        with self.assertRaisesRegex(ValueError, "map.*blank"):
            check_window_feeds(self.capture(), self.tiles)

    def test_missing_or_clipped_feed_cannot_pass_on_the_png_padding(self):
        for rect in ([], [0, 40, 32, 24], [0, 24, 0, 0]):
            with self.subTest(rect=rect), self.assertRaisesRegex(ValueError, "camera.*bounds"):
                check_window_feeds(self.capture(), dict(self.tiles, camera=rect))


class WheelTests(unittest.TestCase):
    def test_web_wheel_matches_the_native_driver_factor(self):
        driver = GameInput(None)
        with patch.object(Input, "step") as dispatch:
            driver.step({"action": "scroll", "target": "StockScroll", "value": 570})
            event = dispatch.call_args.args[0]
            self.assertEqual(event["target"], "StockScroll")
            self.assertAlmostEqual(event["value"] * 0.03, 570 / 120)

            driver.step({"action": "scroll", "target": "StockScroll", "value": 570, "amount": -120})
            self.assertAlmostEqual(dispatch.call_args.args[0]["value"] * 0.03, -1)

    def test_web_wheel_requires_the_same_nonzero_number_as_native(self):
        driver = GameInput(None)
        for value in (0, True, "120", float("inf"), float("nan")):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "finite nonzero"):
                driver.step({"action": "scroll", "value": value})


if __name__ == "__main__":
    unittest.main()

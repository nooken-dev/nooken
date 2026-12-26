import unittest
from unittest.mock import patch

from scripts.ui_runtime_capture import GameInput, Input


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

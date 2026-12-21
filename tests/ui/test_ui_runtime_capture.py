import unittest
from unittest.mock import patch

from scripts.ui_runtime_capture import GameInput, Input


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

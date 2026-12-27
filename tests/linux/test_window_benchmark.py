"""Regression checks for the paired measurements and isolated Wayland harness."""

import argparse
import io
import json
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

# Import the same executable modules as the command-line runners.
sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    import hyprland_outputs as hosted
    import window_benchmark as benchmark
    import window_displays as displays
    import window_management as scenario
    import window_management_suites as suites
finally:
    sys.path.pop(0)


def measured_run():
    return {"dimensions": [960, 540], "configuration": ["renderer", 60], "fps": 60.0}


def scenario_report():
    operations = ("splits", "swap", "fullscreen", "floating", "scroll", "stack", "restore", "workspaces", "close")
    return {
        "draws_us": [index * 10000 for index in range(18)] + [500000],
        "operations": [{"name": name, "begin": 2 * index, "end": 2 * index + 3} for index, name in enumerate(operations)],
        "transitions": {
            name: {"start": 100, "target": 300, "begin": 1, "positions": [100, 100, 100, 180, 260, 300, 300]}
            for name in ("Flip", "Swap", "Fullscreen", "Scroll")
        },
    }


class Measurements(unittest.TestCase):
    def test_pair_order_alternates_and_keeps_each_build_once(self):
        self.assertEqual(list(benchmark.pairs(3)), [
            (1, ("before", "after")), (2, ("after", "before")), (3, ("before", "after")),
        ])

    def test_samples_retain_median_and_spread(self):
        pairs = [{"before": measured_run(), "after": measured_run() | {"fps": value}} for value in (50, 70, 51, 58)]
        summary = benchmark.summarize(pairs, ["fps"])
        self.assertEqual(summary["after"]["fps"], {"min": 50, "median": 54.5, "max": 70})
        self.assertEqual(summary["before"]["fps"]["median"], 60)

    def test_unmatched_samples_different_renderers_and_invalid_readings_fail(self):
        run = measured_run()
        for invalid in (
            [], [{"before": run}], [{"before": run, "after": run | {"dimensions": [640, 480]}}],
            [{"before": run, "after": run | {"configuration": ["changed", 60]}}],
            [{"before": run, "after": run | {"fps": 0}}],
            [{"before": run, "after": run | {"fps": float("inf")}}],
            [{"before": run, "after": run | {"fps": float("nan")}}],
        ):
            with self.subTest(samples=invalid), self.assertRaises(ValueError):
                benchmark.summarize(invalid, ["fps"])

    def test_close_and_pointer_setup_are_separate_from_visible_movement(self):
        report = scenario_report()
        scenario.summarize_draws(report, False)
        self.assertEqual(report["interactive"]["intervals"], 16)
        self.assertEqual(report["interactive"]["fps"], 100)
        self.assertLess(report["total"]["fps"], 100)
        self.assertEqual(report["transitions"]["Flip"]["movement"]["elapsed_ms"], 30)
        self.assertEqual(report["transitions"]["Swap"]["movement"]["frame_ms_p95"], 10)

    def test_instant_change_records_just_the_single_presentation_interval(self):
        report = scenario_report()
        report["transitions"]["Flip"]["positions"] = [100, 100, 300, 300]
        scenario.summarize_draws(report, False)
        self.assertEqual(report["transitions"]["Flip"]["movement"]["intervals"], 1)

    def test_invalid_and_truncated_traces_can_never_be_published(self):
        for change in (
            lambda report: report["draws_us"].__setitem__(3, 0),
            lambda report: report["operations"].pop(2),
            lambda report: report["operations"][-1].update(end=60),
            lambda report: report["transitions"].pop("Swap"),
            lambda report: report["transitions"]["Scroll"].update(positions=[100] * 3),
            lambda report: report["transitions"]["Flip"].update(positions=[100, float("nan"), 300]),
            lambda report: report["transitions"]["Fullscreen"].update(begin=-1),
        ):
            report = scenario_report()
            change(report)
            with self.assertRaises(ValueError):
                scenario.summarize_draws(report, False)
        with self.assertRaises(ValueError):
            scenario.summarize_draws(scenario_report(), True)

    def test_mismatched_build_hash_is_a_hard_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            report = {"screen": 0, "capture": False, "motion": "normal", "sha256": {"bridge": "other"}}
            (folder / "metrics.json").write_text(json.dumps(report))
            options = argparse.Namespace(out=folder.parent, godot=folder, before=folder, cycle_displays=False)
            with patch.object(subprocess, "run"), self.assertRaisesRegex(ValueError, "bridge changed"):
                benchmark.game_run(options, "before", 0, folder.name, {"bridge": "expected"})

    def test_monitor_transfers_are_grouped_by_direction_and_reject_changed_outputs(self):
        def run():
            return {"displays": [
                {"screen": 1, "size": [2560, 1440], "refresh_hz": 60, "move_us": 25000, "windowed_draws": 0},
                {"screen": 0, "size": [1920, 1080], "refresh_hz": 144, "move_us": 51000, "windowed_draws": 1},
            ]}

        pairs = [{"before": run(), "after": run()} for _ in range(2)]
        pairs[1]["after"]["displays"][0]["move_us"] = 27000
        outbound, inbound = benchmark.display_times(pairs)
        self.assertEqual(outbound["after"]["move_us"]["median"], 26000)
        self.assertEqual(inbound["before"]["windowed_draws"], 2)
        pairs[1]["after"]["displays"][1]["refresh_hz"] = 60
        with self.assertRaisesRegex(ValueError, "route"):
            benchmark.display_times(pairs)
        with self.assertRaisesRegex(ValueError, "complete display cycle"):
            benchmark.display_times([{"before": {"displays": []}, "after": {"displays": []}}])

    def test_display_comparison_requires_the_same_game_surface_and_both_samples(self):
        def line(label, width=1440):
            return "DISPLAY_PACING " + json.dumps({
                "configuration": label, "size": [width, 900], "intervals": 240, "fps": 60, "frame_ms_p95": 17.25,
            })
        single, dual = line("one output"), line("two outputs")
        self.assertEqual(len(displays.pacing(single + "\n" + dual)), 2)
        for data in (single, single + "\n" + single, single + "\n" + line("two outputs", 960)):
            with self.assertRaises(ValueError):
                displays.pacing(data)


class SuiteRunner(unittest.TestCase):
    def test_summary_must_account_for_every_engine_invocation(self):
        first = "QA checks 44 issues 0\n"
        second = "QA checks 8 issues 0\n"
        self.assertFalse(suites.counts("keybindings", first))
        self.assertFalse(suites.counts("files", first + second))
        self.assertEqual(suites.counts("keybindings", first + second), {"checks": 52, "issues": 0})
        self.assertEqual(suites.counts("keybindings", "QA checks 7 issues 1\n" + second)["issues"], 1)
        self.assertEqual(suites.counts("dwindle_test", "Dwindle checks 124 failures 0")["checks"], 124)
        self.assertFalse(suites.counts("focus", "QA checks 0 issues 0"))

    def test_private_home_exposes_the_launcher_without_sharing_browser_settings(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            profile = root / "actual"
            launcher = profile / ".local/bin/nooked-firefox"
            launcher.parent.mkdir(parents=True)
            launcher.touch()
            (profile / ".mozilla").mkdir()
            home = root / "scratch"
            with patch.object(Path, "home", return_value=profile):
                suites.link_packages(home, suites.BROWSER)
            self.assertTrue((home / ".local/bin/nooked-firefox").samefile(launcher))
            self.assertFalse((home / ".mozilla").exists())
            self.assertFalse((home / ".local").is_symlink())

    def test_browser_workloads_run_on_separate_private_sessions(self):
        for suite, launcher, browser in (
            ("typing-chrome", "typing", "chrome"),
            ("typing-firefox", "typing", "firefox"),
            ("desktop-load", "desktop-load", "chrome"),
        ):
            with self.subTest(suite=suite), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                options = argparse.Namespace(godot=root / "godot", build=root / "build")
                config = root / "game.toml"
                config.write_text("[game.session]\n")
                env = {"HOME": str(root), "NOOKEN_GAME_CONFIG": str(config), "NOOKEN_PROJECT": str(root / "empty")}
                with patch.object(Path, "home", return_value=root), patch.object(suites, "run_game") as run:
                    suites.application_suite(suite, options, env, root / "game.log")
                command, session, _ = run.call_args.args
                self.assertEqual(command[-1], "--test-" + launcher)
                self.assertEqual(session["NOOKEN_TYPING_BROWSER"], browser)
                self.assertEqual(session["NOOKEN_STAGE_QA"], "1")
                self.assertEqual(suites.APPLICATIONS[suite], "typing_test" if launcher == "typing" else "desktop_load")

    def test_direct_pacing_is_requested_only_on_dozen_under_wslg(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            options = argparse.Namespace(godot=root / "godot", build=root / "build")
            for wsl, driver in (("1", "1"), ("1", "0"), ("0", "1"), ("0", "0")):
                config = root / "game.toml"
                config.write_text("[game.session]\n")
                env = {
                    "HOME": str(root), "NOOKEN_WSLG": wsl, "NOOKEN_DOZEN": driver,
                    "NOOKEN_GAME_CONFIG": str(config), "NOOKEN_PROJECT": str(root / "empty"),
                    "NOOKEN_DIRECT_WAYLAND": "0",
                }
                with patch.object(Path, "home", return_value=root), patch.object(suites, "run_game") as run:
                    suites.application_suite("pacing", options, env, root / "game.log")
                run.assert_called_once()
                command, session, _ = run.call_args.args
                self.assertEqual(command[:2], ["dbus-run-session", "--"])
                self.assertEqual(command[-1], "--test-pacing")
                self.assertEqual(session.get("NOOKEN_PACING_CHECK") == "1", wsl == driver == "1")
                self.assertEqual(session["NOOKEN_DIRECT_WAYLAND"] == "1", wsl == driver == "1")
                self.assertEqual(session["NOOKEN_PLAYER_BUILD"], str(root / "build"))


class PhysicalMonitors(unittest.TestCase):
    def setUp(self):
        self.child = Mock(pid=345)
        self.child.poll.return_value = None
        self.monitors = [
            {"id": 1, "x": 1920, "y": 0, "width": 2560, "height": 1440, "scale": 1, "transform": 0,
             "refreshRate": 60.0, "activeWorkspace": {"id": 4}},
            {"id": 0, "x": 0, "y": 0, "width": 1920, "height": 1080, "scale": 1, "transform": 0,
             "refreshRate": 144.0, "activeWorkspace": {"id": 1}},
        ]
        with patch.object(hosted, "query", return_value=self.monitors):
            self.host = hosted.Host(Path("/unused"), hosted.topology())
        self.windows = [
            {"pid": self.child.pid, "title": f"wlroots - {name}", "mapped": True, "address": f"0x12{m.number}",
             "monitor": m.number, "at": list(m.position), "size": list(m.size), "fullscreen": 2}
            for name, m in zip(hosted.NAMES, self.host.monitors)
        ]

    def test_capture_only_accepts_the_private_pair_at_its_own_geometry(self):
        layout = self.host.layout()
        self.assertEqual(layout, {"WL-1": (1920, 1080, 0), "WL-2": (2560, 1440, 1920)})
        views = [{"name": name, "active": True, "scale": 1, "rect": {"width": w, "height": h, "x": x, "y": 0}}
                 for name, (w, h, x) in layout.items()]
        self.assertEqual(displays.capture_region(views, layout), "0,0 4480x1440")
        with self.assertRaises(ValueError):
            displays.capture_region(views)
        for name in ("DP-1", "WL-3", "HEADLESS-1"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                displays.capture_region([views[0] | {"name": name}, views[1]], {name: layout["WL-1"], "WL-2": layout["WL-2"]})

    def test_ambiguous_geometry_and_unsafe_workspace_selectors_are_rejected(self):
        for change in ({"scale": 1.5}, {"transform": 1}, {"disabled": True}, {"activeWorkspace": {"id": "special"}},
                       {"activeWorkspace": {"id": -1}}, {"activeWorkspace": {"id": 4}}):
            pair = [self.monitors[0] | change, self.monitors[1]]
            with self.subTest(change=change), patch.object(hosted, "query", return_value=pair), self.assertRaises(ValueError):
                hosted.topology()

    def test_occupied_workspace_and_missing_socket_fail_before_launch(self):
        with patch.dict(hosted.os.environ, {}, clear=True), self.assertRaisesRegex(ValueError, "socket"):
            hosted.Host.current()
        with tempfile.TemporaryDirectory() as directory, socket.socket(socket.AF_UNIX) as server:
            display = Path(directory) / "parent"
            server.bind(str(display))
            occupied = [{"mapped": True, "workspace": {"id": 4}}]
            with (
                patch.dict(hosted.os.environ, {"WAYLAND_DISPLAY": str(display)}),
                patch.object(hosted, "query", side_effect=[self.monitors, occupied]),
                self.assertRaisesRegex(ValueError, "empty Hyprland workspaces"),
            ):
                hosted.Host.current()

    def test_a_disconnected_parent_never_moves_an_unrelated_window(self):
        foreign = self.windows[1] | {"pid": 999}
        with (
            patch.object(hosted, "query", return_value=[self.windows[0], foreign]),
            patch.object(hosted.subprocess, "check_output") as call,
        ):
            self.assertFalse(self.host.aligned(self.child))
            call.assert_not_called()

    def test_reconnected_parent_is_identified_again_before_moving_and_fullscreen(self):
        with (
            patch.object(hosted, "query", return_value=self.windows),
            patch.object(hosted.subprocess, "check_output", return_value="ok") as call,
        ):
            self.assertTrue(self.host.aligned(self.child))
            call.assert_not_called()
            new = self.windows[1]
            new.update(address="0x5fff", monitor=0, fullscreen=0)
            self.assertFalse(self.host.aligned(self.child))
            command = call.call_args.args[0][2]
            for part in ("0x5fff", "w.pid == 345", "workspace=4", "follow=false", "window=w"):
                self.assertIn(part, command)
            new["monitor"] = 1
            self.assertFalse(self.host.aligned(self.child))
            self.assertIn('fullscreen({window=w, mode="fullscreen", action="set"})', call.call_args.args[0][2])
            new["fullscreen"] = 2
            self.assertTrue(self.host.aligned(self.child))

    def test_stale_addresses_and_an_exited_child_cannot_dispatch(self):
        window = self.windows[0] | {"fullscreen": 0}
        with patch.object(hosted.subprocess, "check_output") as call:
            for bad in (window | {"address": "0x1\n"}, window | {"pid": 999}):
                with self.assertRaises(RuntimeError):
                    hosted.target_window(self.child, bad, self.host.monitors[0])
            self.child.poll.return_value = 0
            with self.assertRaises(RuntimeError):
                hosted.target_window(self.child, window, self.host.monitors[0])
            call.assert_not_called()


class Isolation(unittest.TestCase):
    def test_wsl_reports_the_native_service_requirement_before_opening_any_windows(self):
        with (
            patch("platform.release", return_value="6.6.87.2-microsoft-standard-WSL2"),
            patch.object(sys, "argv", ["window_displays.py", "--build", ".", "--godot", "fake", "--out", "fake"]),
            patch.object(displays, "private_outputs") as make_seat,
            patch.object(sys, "stderr", new_callable=io.StringIO) as message,
            self.assertRaises(SystemExit),
        ):
            displays.main()
        make_seat.assert_not_called()
        self.assertIn("native Linux", message.getvalue())

    def test_physical_sizes_only_change_the_private_output_rectangles(self):
        for first, second in [((1920, 1080), (2560, 1440)), ((2560, 1440), (1920, 1080))]:
            with self.subTest(first=first):
                layout = displays.output_pair(first, second)
                self.assertEqual(layout, {"HEADLESS-1": (*first, 0), "HEADLESS-2": (*second, first[0])})
                views = [
                    {"name": name, "active": True, "scale": 1,
                     "rect": {"width": width, "height": height, "x": -width if offset else 0, "y": 0}}
                    for name, (width, height, offset) in layout.items()
                ]
                self.assertEqual(displays.capture_region(views, layout), f"-{second[0]},0 4480x1440")
                with self.assertRaises(ValueError):
                    displays.capture_region(views)
                views[1]["name"] = "DP-1"
                with self.assertRaises(ValueError):
                    displays.capture_region(views, layout)

    def test_display_arguments_are_dimensions_only(self):
        self.assertEqual(displays.output_size("1920x1080"), (1920, 1080))
        for invalid in ("", "0x1080", "1920x0", "-1x1080", "1920x1080 scale 2", "1920x1080\n", "DP-1"):
            with self.subTest(invalid=invalid), self.assertRaises(argparse.ArgumentTypeError):
                displays.output_size(invalid)

    def test_recording_geometry_is_limited_to_the_private_outputs(self):
        views = [
            {"name": name, "active": True, "scale": 1,
             "rect": {"width": width, "height": height, "x": -width if offset else 0, "y": 0}}
            for name, (width, height, offset) in displays.OUTPUTS.items()
        ]
        main, left = views
        self.assertEqual(displays.capture_region(views), "-1280,0 2720x900")
        for wrong in (
            [main], [left, left], [main, left | {"name": "DP-1"}], [left, main | {"active": False}],
            [left, main | {"scale": 2}], [left, main | {"rect": main["rect"] | {"width": 1441}}],
            [left, main | {"rect": main["rect"] | {"x": 1}}], [left, main | {"rect": main["rect"] | {"y": 1}}],
        ):
            with self.subTest(outputs=wrong), self.assertRaises(ValueError):
                displays.capture_region(wrong)

    def test_evidence_recorder_rejects_inherited_and_foreign_sockets_before_capture(self):
        with tempfile.TemporaryDirectory() as directory, socket.socket(socket.AF_UNIX) as server:
            root = Path(directory)
            (root / "run").mkdir()
            foreign = root / "real-seat"
            server.bind(str(foreign))
            (root / "run/alias").symlink_to(foreign)
            with patch.object(displays.subprocess, "check_output") as query:
                for extra in ({"WAYLAND_SOCKET": "2"}, {"WAYLAND_DISPLAY": foreign}, {"WAYLAND_DISPLAY": root / "run/alias"}):
                    with self.subTest(env=extra), self.assertRaisesRegex(ValueError, "Refusing"):
                        displays.record_outputs(root, extra, None)
                query.assert_not_called()

    def test_capture_queue_drains_in_request_order_after_a_display_disappears(self):
        with tempfile.TemporaryDirectory() as directory, socket.socket(socket.AF_UNIX) as server:
            root = Path(directory)
            (root / "run").mkdir()
            (root / "capture-outputs").mkdir()
            display = root / "run/private"
            server.bind(str(display))
            environment = {"WAYLAND_DISPLAY": display, "SWAYSOCK": display}
            outputs = [
                {"name": name, "active": True, "scale": 1, "rect": {"width": width, "height": height, "x": left, "y": 0}}
                for name, (width, height, left) in displays.OUTPUTS.items()
            ]

            def grab(command, **options):
                self.assertEqual(options["env"], environment)
                path = command[-1]
                if path.name == "capture-2.jpg":
                    return subprocess.CompletedProcess(command, 1, stderr=b"output unplugged")
                path.write_text(path.name)
                return subprocess.CompletedProcess(command, 0)

            finished = Mock()
            finished.wait.side_effect = [False] * 6 + [True]
            with (patch.object(displays.subprocess, "check_output", return_value=json.dumps(outputs)),
                  patch.object(displays.subprocess, "run", side_effect=grab),
                  patch.object(displays.time, "monotonic_ns", side_effect=range(0, 300_000_000, 10_000_000))):
                stamps = displays.record_outputs(root, environment, finished)
            self.assertEqual(stamps, [20_000, 40_000, 80_000, 100_000, 120_000])
            frames = sorted((root / "frames").glob("*.jpg"))
            self.assertEqual([path.name for path in frames], [f"{index}.jpg" for index in range(5)])
            self.assertEqual([path.read_text() for path in frames], [f"capture-{index}.jpg" for index in (0, 1, 3, 4, 5)])

    def test_inherited_display_fd_and_host_integration_do_not_follow_the_private_seat(self):
        with tempfile.TemporaryDirectory() as directory, socket.socket(socket.AF_UNIX) as server:
            root = Path(directory)
            display = root / "wayland-test"
            server.bind(str(display))
            session = {
                "WSL_INTEROP": "unused", "WSL_DISTRO_NAME": "unused", "WAYLAND_SOCKET": "5",
                "SSH_AUTH_SOCK": "unused", "DISPLAY": ":42", "DBUS_SESSION_BUS_ADDRESS": "unused",
                "NOOKEN_GAME_CONFIG": "unused", "HOME": "unused", "SWAYSOCK": "unused",
            }
            env = scenario.environment(root, root / "bridge", root / "godot", "reduced", display=display, session=session)
            for key in session.keys() - {"HOME", "NOOKEN_GAME_CONFIG"}:
                self.assertNotIn(key, env)
            self.assertEqual(Path(env["HOME"]), root / "home")
            self.assertEqual(Path(env["WAYLAND_DISPLAY"]), display)
            self.assertIn("reduced_motion = true", Path(env["NOOKEN_GAME_CONFIG"]).read_text())

    def test_success_summary_does_not_hide_a_hung_shutdown(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "game.log"
            command = [sys.executable, "-c", 'import time; print("QA checks 4 issues 0", flush=True); time.sleep(30)']
            with self.assertRaises(subprocess.TimeoutExpired):
                scenario.run_game(command, {}, log, timeout=1)
            self.assertIn("QA checks 4 issues 0", log.read_text())

    def test_error_or_leaked_instance_invalidates_a_successful_exit(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "game.log"
            for failure in (
                "FAIL lost focus", "SCRIPT ERROR: invalid geometry", "WARNING: ObjectDB instances leaked at exit",
                "WARNING: 4 ObjectDB instances were leaked at exit (run with --verbose for details).",
                "WARNING: 1 ObjectDB instance was leaked at exit", "missing summary",
            ):
                result = failure if failure == "missing summary" else failure + "\nQA checks 4 issues 0"
                command = [sys.executable, "-c", f"print({result!r})"]
                with self.assertRaises(RuntimeError):
                    scenario.run_game(command, {}, log)

#!/usr/bin/python3
"""Offline Chrome playback, tab selection and pause on a private compositor."""

import argparse
import ctypes as c
import json
import select
import subprocess
import sys
import tempfile
import time
import wave
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "compositor"))
sys.path.insert(0, str(HERE.parents[1] / "platform/linux/bridge/scripts/desktop/portal"))
from app_portal_loopback import SOURCE
from chrome_tabs import _chrome_playing_label
from test_browser import chrome_command
from test_wayland import bind


def check_labels():
    for suffix in ("Audio playing", "Audio playing - Memory usage - 32.1 MB",
                   "Audio playing - High memory usage - 1 GB", "正在播放音频 - 内存用量 - 32 MB"):
        assert _chrome_playing_label("Test - " + suffix)
    for suffix in ("Audio muted", "Audio playing - Audio muted", "Camera in use",
                   "Microphone in use", "Sharing this tab", "音频已静音", "Unknown"):
        assert not _chrome_playing_label("Test - " + suffix)


def exercise(lib, path):
    # Chrome needs non-silent samples for the tab indicator. Both sound
    # backends are disconnected so the test never reaches a real speaker.
    with wave.open(str(path / "test.wav"), "wb") as audio:
        audio.setparams((1, 2, 16000, 0, "NONE", ""))
        audio.writeframes(b"\xe8\x03\x18\xfc" * 16000 * 16)
    media = path / "media.html"
    media.write_text("""<!doctype html><title>Loading</title>
        <audio src="test.wav" loop autoplay onplaying="document.title='Playing'"
               onpause="document.title='Paused'"></audio>
        <script>navigator.mediaSession.metadata = new MediaMetadata({title:"Fixture"})</script>""")
    cover = path / "cover.html"
    cover.write_text("""<!doctype html><title>Cover</title>
        <audio src="test.wav" loop onplaying="document.title='Second'"></audio>
        <script>onkeydown=e=>{if(e.code==="KeyA")document.querySelector("audio").play()}</script>""")
    quiet = path / "quiet.html"
    quiet.write_text("<!doctype html><title>Quiet</title>")
    display = lib.pb_create(1000, 720)
    assert display
    lib.pb_focus(display, 1)
    args = c.c_int(), c.c_int(), c.c_ulonglong()
    refs = tuple(map(c.byref, args))
    env = {
        "PATH": "/usr/bin:/bin", "HOME": str(path), "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": str(path),
        "WAYLAND_DISPLAY": lib.pb_socket(display).decode(), "XDG_SESSION_TYPE": "wayland",
        "GSETTINGS_BACKEND": "memory", "NO_AT_BRIDGE": "1", "ALSA_CONFIG_PATH": "/dev/null",
        "PULSE_SERVER": "unix:" + str(path / "absent"),
    }
    cmd = chrome_command(env, path / "profile", media.as_uri(), "--disable-sync",
                         "--password-store=basic", "--autoplay-policy=no-user-gesture-required")
    command = ["/usr/bin/dbus-run-session", "--", "/usr/bin/python3", "-I", "-B", "-c",
               SOURCE, *cmd, cover.as_uri(), quiet.as_uri()]
    player = {}

    def wait(title, playing, stable=0):
        nonlocal player
        deadline = time.monotonic() + 12
        since = None
        while time.monotonic() < deadline:
            assert proc.poll() is None and lib.pb_poll(display) >= 0
            lib.pb_frame(display, *refs)
            while select.select([proc.stdout], [], [], 0)[0]:
                player = json.loads(proc.stdout.readline()).get("player") or {}
            if (lib.pb_title(display) or b"").startswith(title) and player.get("playing") is playing:
                since = since or time.monotonic()
                if time.monotonic() - since >= stable:
                    return
            else:
                since = None
            time.sleep(.005)
        raise AssertionError((title, lib.pb_title(display), player))

    def send(action):
        msg = {"action": action, "player": player["owner"]}
        proc.stdin.write((json.dumps(msg) + "\n").encode())

    def switch(tab):
        for code, pressed in ((29, 1), (tab + 1, 1), (tab + 1, 0), (29, 0)):
            lib.pb_key(display, code, pressed)

    try:
        with subprocess.Popen(command, env=env, cwd=path, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, bufsize=0) as proc:
            try:
                wait(b"Playing", True, .5)
                assert player["title"] == "Fixture" and player["can_raise"] and player["can_pause"]
                switch(2)
                wait(b"Cover", True, .2)
                lib.pb_focus(display, 0)
                send("raise")
                wait(b"Playing", True)
                lib.pb_focus(display, 1)
                switch(2)
                wait(b"Cover", True)
                send("pause")
                wait(b"Cover", False)
                switch(1)
                wait(b"Paused", False)
                send("play")
                wait(b"Playing", True, .3)
                switch(2)
                wait(b"Cover", True)
                lib.pb_key(display, 30, 1)
                lib.pb_key(display, 30, 0)
                wait(b"Second", True, .5)
                switch(3)
                wait(b"Quiet", True)
                send("raise")
                wait(b"Quiet", True, .5)
                switch(1)
                wait(b"Playing", True)
            finally:
                proc.stdin.close()
                proc.wait(timeout=6)
    finally:
        lib.pb_destroy(display)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path)
    check_labels()
    with tempfile.TemporaryDirectory(prefix="nooken-chrome-audio-") as tmp:
        exercise(bind(parser.parse_args().library), Path(tmp))
    print("PASS Chrome background jump, pause, resume and multiple audible tabs")

"""Companion to --test-controls. Refuse to send actions to a live player."""

import json
import os
from pathlib import Path
import subprocess
import time


def exercise(client, runtime):
    def rpc(method, **params):
        req = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}
        print(json.dumps(req), file=client.stdin, flush=True)
        result = json.loads(client.stdout.readline())
        assert result["id"] == 1 and "result" in result, result
        return result["result"]

    def call(name, expect_error=False, **args):
        result = rpc("tools/call", name="puffin_"+name, arguments=args)
        data = json.loads(result["content"][0]["text"])
        assert result["isError"] == expect_error == ("error" in data), (name, data)
        print("MCP", name, "rejected" if expect_error else "ok", flush=True)
        return data

    def checkpoint(name):
        marker = runtime / "checkpoint"
        temp = runtime / "marker.tmp"
        temp.write_text(name)
        temp.replace(marker)
        until = time.monotonic() + 10
        while marker.exists():
            assert time.monotonic() < until, name
            time.sleep(.05)

    rpc("initialize", protocolVersion="2025-11-25")
    catalog = {entry["name"] for entry in rpc("tools/list")["tools"]}
    assert {"puffin_control", "puffin_workspace", "puffin_set_weather", "puffin_debug_window"} <= catalog
    apps = call("list_apps", refresh=True, query="calculator")
    while apps["pending"]:
        apps = call("list_apps", query="calculator")
    assert sum(item["id"] == "calculator" for item in apps["apps"]) == 1
    assert "exec" not in json.dumps(apps)
    state = call("workspace", limit=1)
    assert state["desks"][0]["id"] == "personal" and state["next_offset"] == 1
    assert not state["windows"] and state["total"] >= 2
    if state["desk"] == "personal":
        desks = call("workspace")["desks"]
        call("set_workspace", desk=next(d["id"] for d in desks if d["id"] != "personal"))
        state = call("workspace")
    assert call("workspace")["layout"] == "dwindle"
    for bad in (False, 0, 11, 1.5):
        call("set_workspace", True, workspace=bad)
    call("set_workspace", True, focus_mode="false")
    for panel in ("launcher", "shortcuts"):
        assert call("open_panel", panel=panel)["panel"] == panel
        assert call("workspace")["panel"] == panel
        call("open_panel", panel="back")
    assert call("app_set", action="save", apps=["calculator"], layout="dwindle")["layout"] == "dwindle"
    call("set_workspace", browser="firefox", layout="tiled", ratio=.6)
    for invalid in ([], ["unknown"], ["calculator"]*2, ["calculator", False], ["/usr/bin/sh"]):
        call("app_set", True, action="save", apps=invalid)
    saved = call("app_set", action="save", apps=["calculator"], layout="tiled")
    desks = call("workspace")["desks"]
    assert next(d for d in desks if d["current"])["app_set"] == saved
    assert not call("workspace")["windows"]
    call("open_app", True, app="/usr/bin/sh")
    call("open_app", True, app="chrome", url="file:///tmp/secret")
    call("open_app", True, app="calculator", args=["--version"])
    first = call("open_app", app="Calculator")
    until = time.monotonic() + 8
    while True:
        state = call("workspace")
        window = state["windows"][0]
        if window["focused"] and window["state"] == "open":
            break
        assert time.monotonic() < until, window
    assert window["id"] == first["id"] and state["layout"] == "tiled"
    assert all(x not in window for x in ("title", "exe", "token", "path"))
    before = call("debug_window", window=first["id"], focused=True)
    assert before["passed"] and before["mapped"] and before["capture"]["frames"] > 0, before
    assert before["protocol"] in ("wayland", "xwayland"), before
    call("debug_window", True, window=first["id"], app="Calculator")
    opened = call("app_set", action="open")
    assert opened["complete"] and opened["opened"] == ["calculator"]
    assert [w["id"] for w in call("workspace")["windows"]] == [first["id"]]
    quiet = call("set_workspace", layout="dwindle", focus_mode=True, ratio=.55)
    assert quiet["layout"] == "dwindle" and quiet["focus_mode"] and quiet["workspace"] == 1
    assert call("workspace")["focus_mode"]
    error = call("place_decor", True, kind="flowers", x=0, z=8)
    assert "Focus" in error["error"]
    handle = first["id"]
    call("window", True, action="move_workspace", window=handle)
    call("window", True, action="move_workspace", window=handle, workspace=0)
    call("window", True, action="focus", window=handle, follow=False)
    assert call("window", action="move_workspace", window=handle, workspace=3)["workspace"] == 3
    assert call("workspace")["workspace"] == 3
    assert call("window", action="toggle_float", window=handle)["floating"]
    assert not call("window", action="toggle_float", window=handle)["floating"]
    assert call("window", action="fullscreen", window=handle)["fullscreen"]
    assert not call("window", action="restore", window=handle)["fullscreen"]
    assert call("window", action="move_workspace", window=handle, workspace=1, follow=False)["workspace"] == 1
    empty = call("workspace")
    assert (empty["workspace"], empty["panel"]) == (3, "walk"), empty
    assert call("set_workspace", workspace=1, focus_mode=False, layout="tiled")["workspace"] == 1
    assert not call("workspace")["focus_mode"]
    call("set_lighting", lighting="night")
    call("set_weather", weather="Snow")
    result = call("set_weather", weather="rainy day")
    assert (result["weather"], result["lighting"]) == ("Rain", "Day")
    assert call("scene")["weather"] == "Rain"
    checkpoint("rain")
    call("window", window=first["id"], action="maximize")
    assert call("workspace")["windows"][0]["maximized"]
    call("window", window=first["id"], action="restore")
    call("window", window=first["id"], action="left")
    assert call("workspace")["layout"] == "floating"
    call("position_window", True, window=first["id"], x=0, y=0)
    call("position_window", True, window=first["id"], x=60, y=60, width=470)
    call("window", True, window=first["id"], action="close")
    call("position_window", window=first["id"], x=64, y=94, width=460, height=520)
    until = time.monotonic() + 5
    while True:
        placed = call("workspace")["windows"][0]
        if (placed["frame"]["x"], placed["frame"]["y"]) == (64, 94) and placed["content"]["width"] == 460:
            break
        assert time.monotonic() < until, placed
    while True:
        resized = call("debug_window", window=first["id"], width=460, height=520,
                       after_frame=before["capture"]["frames"])
        if resized["passed"]:
            assert resized["capture"]["texture_px"] == [460, 520], resized
            break
        assert time.monotonic() < until, resized
    assert call("window", window=first["id"], action="detach")["detached"]
    detached = call("workspace")["windows"][0]
    assert detached["state"] == "detached" and "screen" not in detached
    call("window", window=first["id"], action="focus")
    call("window", window=first["id"], action="minimize")
    assert call("workspace")["windows"][0]["state"] == "minimized"
    checkpoint("world")
    call("window", window=first["id"], action="focus")
    assert call("workspace")["windows"][0]["focused"]
    call("window", window=first["id"], action="spatial")
    assert call("settings")["outfit"]["visor"]
    call("set_outfit", visor=False)
    call("window", True, window="a"*24, action="focus")
    call("close_window", window=first["id"])
    until = time.monotonic() + 6
    while call("workspace")["windows"]:
        assert time.monotonic() < until
    call("close_window", True, window=first["id"])
    call("set_workspace", desk="personal", layout="floating")
    assert call("workspace")["desk"] == "personal"
    call("app_set", True, action="save", apps=["calculator"])
    call("set_workspace", desk=state["desk"])
    call("open_panel", panel="settings")
    assert not call("ui")["enabled"]
    call("control", True, id="b"*24)
    call("open_panel", panel="agent_access")
    checkpoint("access")
    assert not call("ui")["controls"]
    call("open_panel", panel="settings")
    buttons = call("ui", limit=50)["controls"]
    assert not {"Agent access", "Quit game", "Backups"} & {b["label"] for b in buttons}
    snow = next(c for c in buttons if c["label"] == "Snow")
    call("control", id=snow["id"])
    assert call("settings")["weather"] == "Snow"
    checkpoint("settings")
    call("open_panel", panel="apps")
    call("control", True, id=snow["id"])
    search = next(c for c in call("ui")["controls"] if c["kind"] == "search")
    call("control", id=search["id"], search="calculator")
    assert "Calculator" in [c["label"] for c in call("ui")["controls"]]
    call("open_panel", panel="agent_access")
    checkpoint("revoke")
    assert not call("ui")["enabled"]
    call("control", True, id=search["id"], search="chrome")
    call("open_panel", panel="island")
    call("set_weather", weather="clear")
    assert call("settings")["weather"] == "Clear"
    print("PASS Real MCP desktop, live weather, app and panel controls", flush=True)


def main():
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    if (str(runtime) != os.environ.get("PUFFIN_MCP_TEST_ROOT")
            or runtime.parent != Path("/tmp") or not runtime.name.startswith("puffin-ui.")
            or runtime.is_symlink() or runtime.stat().st_uid != os.getuid()
            or len(list(runtime.glob("puffin-mcp-*"))) != 1):
        raise RuntimeError("Start via scripts/launch/linux.sh --test-controls with a disposable game")
    path = Path(__file__).resolve().parents[3] / "platform/linux/mcp/launch.sh"
    with subprocess.Popen([str(path)], text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as client:
        try:
            exercise(client, runtime)
        finally:
            client.stdin.close()
            client.wait(timeout=5)
    (runtime / "completed").touch()


if __name__ == "__main__":
    main()

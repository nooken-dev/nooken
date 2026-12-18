#!/usr/bin/python3
"""Exercise the real terminal and hook transport without an account or model."""
import argparse
import json
import os
import subprocess
import time
from pathlib import Path

base = Path(os.environ["PUFFIN_WORKSPACE_QA"])
assert base.name.startswith("workspace.") and Path.home() == base / "home"
assert Path(os.environ["CLAUDE_CONFIG_DIR"]) == base / "profile"
assert (base / "profile/settings.json").read_bytes() == b"{}"
parser = argparse.ArgumentParser()
parser.add_argument("--settings", type=Path, required=True)
parser.add_argument("--resume", action="store_true")
args = parser.parse_args()
assert args.settings.parent.name.startswith("puffin-claude-")
assert args.settings.is_file() and args.settings.parent.stat().st_mode & 0o777 == 0o700
events = json.loads(args.settings.read_text())["hooks"]
for name, fields in [
    ("UserPromptSubmit", {"prompt": "private fixture"}),
    ("SubagentStart", {"agent_id": "test-child"}),
    ("PreToolUse", {"agent_id": "test-child", "tool_name": "Read"}),
]:
    assert events[name][0]["hooks"][0]["type"] == "command"
    subprocess.run(
        ["/usr/bin/python3", "-I", "-B", args.settings.with_name("observe.py")],
        input=json.dumps({"hook_event_name": name, **fields}).encode(),
        check=True,
    )
(base / ("resume" if args.resume else "new")).write_text(str(Path.cwd()))
print("Claude fixture ready", flush=True)
time.sleep(50)

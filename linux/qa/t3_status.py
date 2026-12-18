#!/usr/bin/python3
"""Replay status changes only inside an empty T3 profile made by --test-t3-crew.

The real client creates its own schema. No provider, paid request, user prompt,
or message payload is required for this lifecycle test.
"""
import os
from pathlib import Path
import sqlite3
import sys

root = Path(os.environ["PUFFIN_WORKSPACE_QA"])
step = sys.argv[1]
if (not root.is_absolute() or root != root.resolve() or not root.name.startswith("workspace.")
        or not (root / "t3-crew.fixture").is_file() or Path(os.environ["XDG_DATA_HOME"]) != root / "data"):
    sys.exit("Use a new T3 crew test directory.")
paths = list(root.glob("data/puffin-bay/sessions/*/t3-0/state/userdata/statev2.sqlite"))
if len(paths) != 1 or paths[0] != paths[0].resolve() or paths[0].stat().st_nlink != 1:
    sys.exit("Expected one isolated T3 profile.")

with sqlite3.connect(paths[0].as_uri() + "?mode=rw", uri=True) as db:
    db.execute("BEGIN IMMEDIATE")
    if step == "start":
        if db.execute("SELECT 1 FROM orchestration_v2_projection_threads LIMIT 1").fetchone():
            sys.exit("Refusing to use a non-empty profile.")
        db.execute("""INSERT INTO orchestration_v2_projection_threads
                   (thread_id, project_id, title, default_provider, runtime_mode, interaction_mode,
                    created_at, updated_at, payload_json)
                   VALUES ('qa', 'fixture', 'Test', 'codex', 'default', 'default', '1', '1', '{}')""")
        db.execute("""INSERT INTO orchestration_v2_projection_runs
                   (run_id, thread_id, ordinal, provider, status, requested_at, payload_json)
                   VALUES ('qa-run', 'qa', 1, 'codex', 'running', '1', '{}')""")
        db.execute("""INSERT INTO orchestration_v2_projection_turn_items
                   (turn_item_id, thread_id, run_id, ordinal, type, status, updated_at, payload_json)
                   VALUES ('qa-item', 'qa', 'qa-run', 1, 'reasoning', 'running', '1', '{}')""")
    elif step in ("web_search", "file_change", "command_execution", "user_input_request", "assistant_message"):
        db.execute("""UPDATE orchestration_v2_projection_turn_items SET type=?, status=?
                   WHERE thread_id='qa' AND turn_item_id='qa-item'""",
                   (step, "waiting" if step == "user_input_request" else "running"))
    elif step == "finish":
        db.execute("""UPDATE orchestration_v2_projection_runs SET status='completed', completed_at='2'
                   WHERE thread_id='qa' AND run_id='qa-run'""")
    else:
        sys.exit("Unknown fixture step.")

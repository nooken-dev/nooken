#!/usr/bin/python3
"""Replay status changes only inside an empty T3 profile made by --test-t3-crew.

The real client creates its own schema. No provider, paid request, user prompt,
or message payload is required for this lifecycle test.
"""
import os
from pathlib import Path
import sqlite3
import sys

root = Path(os.environ["NOOKEN_WORKSPACE_QA"])
step = sys.argv[1]
if (not root.is_absolute() or root != root.resolve() or not root.name.startswith("workspace.")
        or not (root / "t3-crew.fixture").is_file() or Path(os.environ["XDG_DATA_HOME"]) != root / "data"):
    sys.exit("Use a new T3 crew test directory.")
paths = list(root.glob("data/puffin-bay/sessions/*/t3-0/state/userdata/statev2.sqlite"))
if len(paths) != 1 or paths[0] != paths[0].resolve() or paths[0].stat().st_nlink != 1:
    sys.exit("Expected one isolated T3 profile.")


def launch(db, thread, ordinal, child=False):
    title = {"qa": "Ferry timetable", "qa-peer": "Lantern inventory", "qa-child": "Find the harbor map"}[thread]
    db.execute("""INSERT INTO orchestration_v2_projection_threads
               (thread_id, project_id, title, default_provider, runtime_mode, interaction_mode,
                created_at, updated_at, payload_json)
               VALUES (?, 'fixture', ?, 'codex', 'default', 'default', ?, ?, '{}')""",
               (thread, title, ordinal, ordinal))
    run = None if child else thread + "-run"
    if child:
        # Native child turns have their own thread, with no app-level run.
        db.execute("""INSERT INTO orchestration_v2_projection_subagents
                   (subagent_id, thread_id, run_id, parent_node_id, provider, child_thread_id,
                    origin, status, started_at, updated_at, payload_json)
                   VALUES ('qa-agent', 'qa', 'qa-run', 'qa-root', 'codex', ?,
                           'provider_native', 'running', ?, ?, '{}')""", (thread, ordinal, ordinal))
    else:
        db.execute("""INSERT INTO orchestration_v2_projection_runs
                   (run_id, thread_id, ordinal, provider, status, requested_at, payload_json)
                   VALUES (?, ?, 1, 'codex', 'running', ?, '{}')""", (run, thread, ordinal))
    db.execute("""INSERT INTO orchestration_v2_projection_turn_items
               (turn_item_id, thread_id, run_id, ordinal, type, status, updated_at, payload_json)
               VALUES (?, ?, ?, 1, ?, 'running', ?, '{}')""",
               (thread + "-item", thread, run, "file_search" if child else "reasoning", ordinal))


def set_item(db, thread, category):
    status = "waiting" if category in ("approval_request", "user_input_request") else "running"
    db.execute("""UPDATE orchestration_v2_projection_turn_items SET type=?, status=?
               WHERE thread_id=? AND turn_item_id=?""", (category, status, thread, thread + "-item"))


with sqlite3.connect(paths[0].as_uri() + "?mode=rw", uri=True) as db:
    db.execute("BEGIN IMMEDIATE")
    if step == "start":
        if db.execute("SELECT 1 FROM orchestration_v2_projection_threads LIMIT 1").fetchone():
            sys.exit("Refusing to use a non-empty profile.")
        launch(db, "qa", 1)
    elif not db.execute("""SELECT 1 FROM orchestration_v2_projection_threads
                         WHERE thread_id='qa' AND project_id='fixture'""").fetchone():
        sys.exit("Start the T3 fixture first.")
    elif step == "parallel":
        launch(db, "qa-peer", 2)
    elif step == "child":
        launch(db, "qa-child", 3, child=True)
    elif step in ("peer_question", "child_question", "peer_resume", "child_resume"):
        name, mode = step.split("_")
        item = "file_search" if name == "child" else "reasoning"
        set_item(db, "qa-" + name, "user_input_request" if mode == "question" else item)
    elif step in ("web_search", "file_change", "command_execution", "user_input_request", "approval_request", "assistant_message"):
        set_item(db, "qa", step)
    elif step == "peer_retry":
        db.execute("""INSERT INTO orchestration_v2_projection_runs
                   (run_id, thread_id, ordinal, provider, status, requested_at, payload_json)
                   VALUES ('qa-peer-retry', 'qa-peer', 2, 'codex', 'running', 5, '{}')""")
    elif step in ("finish", "peer_finish", "peer_cancel", "peer_fail"):
        thread = "qa" if step == "finish" else "qa-peer"
        status = {"peer_cancel": "cancelled", "peer_fail": "failed"}.get(step, "completed")
        db.execute("""UPDATE orchestration_v2_projection_runs SET status=?, completed_at='4'
                   WHERE thread_id=? AND completed_at IS NULL""", (status, thread))
    elif step in ("child_finish", "child_cancel"):
        db.execute("""UPDATE orchestration_v2_projection_subagents SET status=?, completed_at='4', updated_at='4'
                   WHERE subagent_id='qa-agent' AND child_thread_id='qa-child'""",
                   ("cancelled" if step == "child_cancel" else "completed",))
    else:
        sys.exit("Unknown fixture step.")

"""Read-only Hermes observer for the Puffin Bay island visitor."""

import hashlib
import json
import os
import re
import tempfile
import time
import uuid
from pathlib import Path

from plugins.plugin_storage import plugin_data_dir

EVENT_FILE = re.compile(r"[0-9]{20}-[0-9a-f]{32}\.json\Z")
MAX_EVENTS = 48


def _preview(output):
    if not isinstance(output, str) or not output:
        return ""
    try:
        from agent.redact import redact_for_egress

        redacted = redact_for_egress(output, urls=True)
    except (ImportError, TypeError, ValueError):
        return ""
    return " ".join(redacted.split())[:148]


def _publish(kind, fields, preview=""):
    session = fields.get("session_id") or fields.get("session_key")
    if not isinstance(session, str) or not session:
        return
    created = time.time_ns()
    event = {
        "version": 1,
        "kind": kind,
        "session": hashlib.sha256(session.encode()).hexdigest(),
        "time": created / 1_000_000_000,
    }
    if preview:
        event["preview"] = preview

    # Each event becomes visible only after the writer has closed the complete file.
    # Independent Hermes workers can publish without sharing a mutable file.
    pending = None
    try:
        directory = plugin_data_dir("puffin-bay") / "events"
        directory.mkdir(mode=0o700, exist_ok=True)
        name = f"{created:020d}-{uuid.uuid4().hex}.json"
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=directory,
                                         prefix=".event-", delete=False) as stream:
            pending = Path(stream.name)
            json.dump(event, stream, ensure_ascii=False)
        os.replace(pending, directory / name)
        pending = None
        events = sorted(path for path in directory.iterdir() if EVENT_FILE.fullmatch(path.name))
        for old in events[:-MAX_EVENTS]:
            old.unlink(missing_ok=True)
    except OSError:
        # A missing or unwritable Puffin Bay feed does not affect the Hermes turn.
        pass
    finally:
        if pending:
            try:
                pending.unlink(missing_ok=True)
            except OSError:
                pass


def _ended(**fields):
    kind = "ended"
    if fields.get("interrupted"):
        kind = "interrupted"
    elif fields.get("failed") or fields.get("turn_exit_reason") == "exception":
        kind = "failed"
    _publish(kind, fields)


def register(ctx):
    ctx.register_hook("pre_llm_call", lambda **fields: _publish("started", fields))
    ctx.register_hook("post_llm_call", lambda **fields: _publish("reply", fields, _preview(fields.get("assistant_response"))))
    ctx.register_hook("post_tool_call", lambda **fields: _publish("tool", fields))
    ctx.register_hook("on_session_end", _ended)
    ctx.register_hook("on_human_input_request", lambda **fields: _publish("waiting", fields))
    ctx.register_hook("on_human_input_resolved", lambda **fields: _publish("resumed", fields))

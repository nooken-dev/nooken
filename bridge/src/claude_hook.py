"""Claude Code command hook. Report an action, never prompts or tool arguments."""
import hashlib
import json
import socket
import sys
from pathlib import Path


def activity(event):
    hook = event.get("hook_event_name")
    if hook == "PreToolUse":
        tool = event.get("tool_name", "")
        if tool in ("Read", "NotebookRead"):
            return "read"
        if tool in ("Grep", "Glob", "ToolSearch"):
            return "search"
        if tool in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
            return "edit"
        if tool in ("Bash", "PowerShell"):
            return "command"
        if tool in ("WebSearch", "WebFetch"):
            return "web"
        if tool == "AskUserQuestion":
            return "question"
        return "tool"
    if hook == "Notification" and event.get("notification_type") != "permission_prompt":
        return None
    return {
        "UserPromptSubmit": "think",
        "SubagentStart": "think",
        "SubagentStop": "done",
        "PermissionRequest": "question",
        "Notification": "question",
        "PostToolUse": "think",
        "PostToolUseFailure": "think",
        "Stop": "done",
        "StopFailure": "failed",
        "SessionEnd": "idle",
    }.get(hook)


def report():
    # A large tool result can exceed the cap. Consume the rest without
    # retaining it so a closed pipe cannot interrupt the user's tool.
    data = sys.stdin.buffer.read(2**20)
    if len(data) == 2**20:
        while sys.stdin.buffer.read(65536):
            pass
        return
    event = json.loads(data)
    action = activity(event)
    if not action:
        return
    agent = event.get("agent_id")
    key = hashlib.blake2s(agent.encode(), digest_size=8).hexdigest() if agent else "-"
    with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
        sock.setblocking(False)
        sock.sendto(f"{key} {action}".encode(), str(Path(__file__).with_name("activity")))


if __name__ == "__main__":
    try:
        report()
    except (OSError, ValueError, TypeError, AttributeError, RecursionError):
        pass  # Activity is optional, including after leaving Puffin Bay.

# Working agents

[Watch Pip look for a file, run a command and ask you a question](../evidence/desktop/pip-at-work.mp4). This 22-second in-game recording uses a disposable project and a real Codex process with a local test provider. The provider supplies a repeatable request about paint. The command results, island movements, click targets and answer round trip are live.

![Pip reads a folder beside the desk at Seaside Studio. A short caption identifies the worker, corner and activity.](../evidence/desktop/pip-reading.png)

## Meet Pip

1. Press **M** on the island and choose the project you want to work in. Press **Ctrl + J** to open Pip. Check the project folder and leave **Read only** selected for a first visit.
2. Try “Find a text file in this project, read it, check its line count and ask me which section to look at next.” Sending a prompt uses your configured Codex account. The model chooses its tools and how to ask you.
3. Walk around. Look for the otter in a beret. Pip searches with a magnifying glass, gathers papers and heads for a desk, studies a page or types on a little computer. The folder is a visual cue. Carrying it has no effect on file locations or permissions.
4. Click the otter or the caption above it, or stand near the worker and press **E**. You return to the conversation that started the work. **Activity** shows up to twelve recent steps and lets you stop just that task. Stopping cannot undo changes an agent has already made.

Pip can do one job in each [work corner](Corners.md) at a time. Extra jobs bring helpers with different outfits. Check the project name on the label, especially if several jobs are running. The workers use available desks and storage, walk around obstacles, and follow you between the island and rooms. They leave your own walking route alone. If there is no safe place to stand or a closed door blocks the way, the task stays accessible from the phone and dock. No headset is required.

## When someone needs you

A gold label and a wave mean a worker wants your attention. They come alongside you without opening anything or taking over the keyboard.

- **Live question**. Open the worker, choose an answer or type one if allowed, then select **Send answer**. For multiple questions, use **Next** to review them before sending. This replies to the same turn. The chat draft stays separate. A replaced or cancelled question cannot accept a late click.
- **Later** gives you a minute without being followed. The request stays available. Use **Ctrl + Alt + K** on Linux and search **waiting**, or open Pip’s task list. If you return through chat, select **Answer**.
- **Question for you** on a finished reply is a reading reminder. Puffin Bay checks the last line of an unread reply for a closing question mark. Open it to read the full message. A follow-up needs a new turn.
- **Native app**. Select the worker to bring back the original Linux window, even after changing computers, minimizing the app or detaching its display. Answer in that application. Its tabs and conversation picker stay under the app’s control.

## Which activities reach the island

| Source | When a worker appears | Where talking takes you |
| --- | --- | --- |
| Pip on Linux and Windows | Codex app-server reports turn progress, tools, file activity and supported questions | The exact project and Pip chat, or its pending question |
| Managed Linux OpenCode 2.5.1 | A temporary plugin reports tools, replies, forms and permission prompts | The same OpenCode terminal |
| Managed Linux Codex CLI 0.177.4 | A fixed status field reports working, thinking and background commands. This channel cannot distinguish a question or a file read. | The same Codex terminal |
| Linux T3 Code launched from the island | An agent explicitly sends [MCP activity](../linux/mcp/README.md#report-a-job) or a matching notification | The same T3 window. Select the thread there if you switched conversations. |

Native apps have one worker per managed window. Multiple sessions in a single OpenCode window share it, with outstanding input taking priority. Opening an idle application does not create a job. The game does not watch external Windows or Linux sessions. A T3 window alone gives no structured activity feed. Explicit reports time out after 90 seconds without an update.

For per-launch controls, set `PUFFIN_OPENCODE_EVENTS=0` or `PUFFIN_CODEX_EVENTS=0` before starting the Linux game. The OpenCode integration uses a private, temporary plugin and a dedicated standalone process. It leaves an existing inline `OPENCODE_CONFIG_CONTENT` alone. Both automatic adapters check the managed version installed by `linux/install-agents.sh`. Their settings apply only to the launched client. The optional MCP server requires `--mcp`.

### Privacy and limits

The label shows the source, corner and a short action. Pip’s activity panel can show file basenames. No commands, paths, question text or answers are copied onto the label. Recent activity and live question forms last for the turn. Normal chat history and replies still follow the project’s save rules. Avoid entering secrets. Secret fields and unsupported requests are declined. The question form grants no permission to run commands or change the selected sandbox. The agent may read project files even in read-only mode.

Tool reports can arrive faster than an animation. The worker shows a short sequence of recent actions. A question, cancellation or completion takes priority. Shutting down ends running work.

## Reproduce the checks

Run these from a prepared [Linux checkout](Linux.md) with the managed CLIs installed and support for unprivileged user and network namespaces. The loopback tests use isolated fixtures and local provider responses. They need no account login.

```sh
bash linux/run.sh --test-crew
# For the WSL high-refresh renderer
bash linux/run.sh --high-refresh --test-crew

# Test native tool events, reopening a minimized terminal and answering a form
bash linux/run.sh --prepare
/usr/bin/python3 -I -B linux/qa/opencode_loopback.py --island
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 -B linux/mcp/test_server.py
```

The Codex fixture creates a brief, exercises search, carrying, reading and command execution, walks away and back, clicks the worker, submits a paint choice and checks the answer on the original turn. Other tests cover two simultaneous projects, stale requests, partial responses, visitor collisions, walls, indoor rebuilds and recovery after cancellation. The Linux workspace suite exercises explicit reports against a real T3 window.

### Frame timing

These [five-second samples](../evidence/desktop/worker-measurements.json) used Godot 4.8, Forward+, 1600 × 960, 2× MSAA and an RTX 5090. The active case includes player movement and one worker following with a pending question. Startup, screenshots and movie encoding are outside each sample.

| Rendering path | Idle FPS | Following FPS | 95th percentile frame time while following |
| --- | ---: | ---: | ---: |
| Windows D3D12 with WSL Linux services | 160.04 | 160.04 | 6.91 ms |
| Linux Godot under WSLg with Dozen | 62.43 | 62.13 | 16.60 ms |

These are game frame rates on one development machine. They do not measure response time from a remote model, native Linux desktop performance or the cost of a busy island full of applications.

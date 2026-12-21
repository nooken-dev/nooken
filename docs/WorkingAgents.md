# Working agents

[Watch Pip look for a file, run a command and ask you a question](evidence/desktop/pip-at-work.mp4). This 22-second in-game recording uses a disposable project and a real Codex process with a local test provider. The provider supplies a repeatable request about paint. The command results, island movements, click targets and answer round trip are live.

![Pip reads a folder beside the desk at Seaside Studio. A short caption identifies the worker, corner and activity.](evidence/desktop/pip-reading.png)

## Meet Pip

1. Press **M** on the island and choose the project you want to work in. Press **Ctrl + J** to open Pip. Check the project folder and leave **Read only** selected for a first visit.
2. Try “Find a text file in this project, read it, check its line count and ask me which section to look at next.” Sending a prompt uses your configured Codex account. The model chooses its tools and how to ask you.
3. Look for the otter in a beret. When reading, Pip looks for a shared file or a matching filename in the area, then for nearby file storage. Watch for a drawer sliding open, a chest lid lifting and Pip sorting through a folder. The animation leaves the contents and their permissions alone. If you open the chest too, it stays open until both of you finish.
4. Click the otter or the caption above it, or stand near the worker and press **E**. You return to the conversation that started the work. **Activity** shows up to twelve recent steps and lets you stop just that task. Stopping cannot undo changes an agent has already made.

Pip can do one job in each [work corner](Corners.md) at a time. Extra jobs bring helpers with different outfits. Check the project name on the label, especially if several jobs are running. Workers stay with the task when you walk away or change rooms. They can come find you across rooms for a pending question. If the way is blocked, you can still reach the task from the phone and dock.

## Recognize a worker

| Job | Default character | What to look for |
| --- | --- | --- |
| Built-in Codex chat | Pip the otter | Beret and field book |
| Codex CLI | Arctic fox | Pointed ears, white tail and a blue shirt with `>_` |
| Claude Code | Puffin | Orange beak, sailor cap and field notebook |
| OpenCode | Red panda | Ringed tail, rust cheeks and a white square on a dark sweater |
| T3 Code | Lilac rabbit | One folded ear, a cotton tail and a purple T3 sweater |

T3 Code and OpenCode can give a conversation a different animal when they report its model. Look for the barn owl with a compass and field pockets, or the axolotl with a waterproof radio and a hydrophone. Hover over a worker’s label to see its full model and harness when available. Click a root agent to open its conversation. A subagent’s bubble opens its parent conversation when the app can confirm the destination.

Open **Settings → Agent characters** to choose which animals represent your agents. Pick an app and a detected model or enter the full model ID. **Any model** sets a default for the app. Use **Runtime** to distinguish agents using different runtimes inside the same app. Right-click a worker and choose **Assign character…** to start with that worker’s details.

Select one character for a fixed appearance or several for a random pick when a worker arrives. The island prefers characters that are free for that rule. Exact model rules take priority over app defaults. Within either match, a specific runtime takes priority over **Any runtime**. The rules are saved with the island profile and each worker keeps its character for the visit.

## Open an existing Claude profile

Press **F8 → Claude → Open Claude** on Linux or macOS. The same in-game panel as Pip shows streaming replies, attachments, tasks and follow-ups. Use the **Codex** or **Claude** button to switch providers without losing a draft. Each provider remembers its own conversation in each corner.

Install and configure [Claude Code](https://code.claude.com/docs/en/setup) for the current OS user. Puffin Bay runs Claude Code in the background with its existing provider, credentials, settings, skills, plugins, hooks and MCP configuration. It uses the same home and any inherited `CLAUDE_CONFIG_DIR`. A WSL installation uses the Linux account. **Profile** shows the model, skills and MCP server names Claude Code reported on the last turn for this folder.

**Chats** and **F8 → Claude → Chat history** list conversations in this corner and local Claude Code sessions from other projects. Selecting an outside session copies its visible conversation into this island save. Large sessions show recent messages. Follow-ups use the original session ID and working folder. Restore a missing folder before resuming it. A session from another folder stays read-only here.

Each turn starts in **Read only**. Choose **Ask to edit** before sending to allow Claude to request individual project writes and MCP tool calls. Approvals apply once. These controls limit the tools available to the model. Your own configured hooks still run. **Open in Terminal** is a separate option for the full CLI, including shell tools and slash commands.

Claude Desktop and [claude.ai chats](https://claude.ai/recents) stay with the signed-in account. Use the link at the bottom of **Chats** to reach them. On a Mac without Claude Desktop this opens Safari. Desktop-only settings and conversations are separate from Claude Code sessions.

Game-hosted terminals add temporary [Claude Code hooks](https://code.claude.com/docs/en/hooks) for the current launch. They report activity names and short-lived worker identifiers. Prompts, tool arguments, file paths and replies stay out of the island’s activity feed. Set `PUFFIN_CLAUDE_EVENTS=0` before starting the game to disable these hooks. The CLI also runs if Python 3 is unavailable or a policy blocks hooks, with no visitor updates. On Mac, the native desktop option opens Terminal directly, without tracking its activity.

## Manage a visit

Press **Esc** to return to the island after starting a job. New visitors arrive in a swirl of light when the island is visible. Pip already lives here, so the light marks the start and end of an assignment.

Between work stops, visitors take unhurried walks to different parts of the island. They pause at gardens and other landmarks, sit on free benches while working, and sometimes follow a butterfly or shorebird for a short distance.

When you go inside, a visitor following you knocks and rings the bell. Choose **Let in** to invite that visitor through the doorway or **Not now** to leave them outside. Any question stays open either way. You can still answer in the conversation. Each visitor needs a separate invitation each time you enter a room.

Click a visitor or their label to see just that agent’s window. It opens centered at up to 80% of the workspace width. The title-bar maximize button expands it when you need more room. **Esc** returns you to the island. Use the dock to go back to the usual window layout. Other apps keep their places and continue working.

Subagents leave automatically when their turns end. A finished root agent waits with **Done** on its bubble. For a native app, Puffin Bay counts a reply as seen after you view that conversation for about half a second. Pip uses the individual chat’s unread marker. Root agents say goodbye when you leave the conversation after reading. A follow-up keeps the same visitor, even if the goodbye has started.

Right-click a visitor or their label for these controls.

| Action | What happens |
| --- | --- |
| **Follow me** | The visitor walks with you around obstacles and travels between islands with you. They stay after you read their reply. **Settle** and **Snooze** pause following. Choose **Stop following** to end it. |
| **Settle** | The visitor walks aside, sits down and waits quietly. Click to open the conversation or right-click and choose **Resume**. |
| **Snooze for 10 minutes** | The visitor waits to the side until the timer ends. A pending question brings them back. You can resume early. |
| **Archive** | Dismiss this visit. The task continues and its conversation stays available through the dock or Pip’s history. A new task can bring the visitor back. |

## Browser work

To watch T3 Code research something, ask it to **use its built-in preview browser**. Minimize T3 Code or press **Esc** to return to the island. The rabbit sits down and raises a paw when the first live page arrives. The glass follows the controlled page, including scrolling and video. A small pointer and a pulsing ring mark moves and clicks reported by T3. The paw gestures are animation only. A search that returns text alone keeps the worker typing with the chair packed.

Everyone looking at the island can see the projected page. The managed Linux T3 app shares only the agent-controlled browser guest of a matching live thread. Switching away from the guest, taking manual control, a pending question or the end of the turn clears the image. To keep the rabbit but disable this automatic projection, set `PUFFIN_T3_PREVIEW=0` before starting the game.

Other agents can [link a dedicated Chrome or Firefox window](../platform/linux/mcp/README.md#report-a-job) on their Linux desk. The linked window stays visible on the hologram when you switch focus. Minimizing or closing that browser, unlinking it or ending the job clears the image. The glass is view-only. Interact with the page in its browser.

Automatic capture is specific to the local Electron build pinned by `platform/linux/install-t3.sh`. The bridge checks its launcher and main bundle, then loads a temporary adapter for that launch. It leaves the installation unchanged. Only the webview's latest frame is kept for display, at up to 800 × 512 and eight updates per second. No preview frames go into the island save or the MCP. Remote streams and unrecognized builds can use an explicit browser link.

## When someone needs you

A worker runs over only for pending input. A gold label identifies the worker without taking over the keyboard.

- **Quick choice**. For a single clear yes/no question, the worker holds up one button in each paw within talking distance. Hover over either button to read the question and its answer. The green check accepts and the red × declines. Release on the button to send your choice, or drag off it to cancel. A successful press plays a click and the button springs back. Click Pip's caption for the full question form. A managed agent can also ask for an ordinary decision using `puffin_confirm`.
- **Live question**. Open the worker, choose an answer or type one if allowed, then select **Send answer**. For multiple questions, use **Next** to review them before sending. This replies to the same turn. The chat draft stays separate. A replaced or cancelled question cannot accept a late click.
- **Later** gives you a minute without being followed. The request stays available. Use **Ctrl + Alt + K** on Linux and search **waiting**, or open Pip’s task list. If you return through chat, select **Answer**.
- **Done · Question** on a finished reply is a reading reminder. Puffin Bay checks the last line of an unread reply for a closing question mark. Open it to read the full message. A follow-up needs a new turn.
- **Native app**. Click the gold button or select the worker to bring back the original Linux window, even after changing computers, minimizing the app or detaching its display. Answer prompts from the app itself there, including permission requests. The button stays available on the island while the request is pending.

## Which activities reach the island

| Source | When a worker appears | Where talking takes you |
| --- | --- | --- |
| Pip on Linux and Windows | Each active corner gets an otter. Delegated jobs get their own helpers. | The owning Pip chat, including work reported inside it |
| In-game Claude on Linux and Mac | Each active corner gets a puffin. | The owning Claude conversation |
| Managed Linux OpenCode 2.5.1 | Each open tab with a session ID and each working subagent gets a visitor. | The root tab, including when you click one of its subagents |
| Managed Linux Codex CLI 0.177.4 | Each observed thread or child task gets a visitor. Local status and writer locks identify the threads owned by this terminal. | The owning terminal. Use the CLI's thread switcher if another conversation is active. |
| Claude Code in a hosted Linux or Mac terminal | The active session and its reported subagents each get a visitor. | The terminal where the parent and its helpers are running. |
| Linux T3 Code launched from the island | Each live local thread and subagent gets a visitor. | The root conversation or the clicked subagent’s confirmed parent |

Minimize T3 Code or press **Esc** to see its worker. Click the worker or press **E** beside it to reopen the same window. Answer questions and review approvals inside T3 Code.

Workers keep their identity when you move a tab or minimize the app. The bubble shows the chat title above the activity and starts with **Subagent** for delegated work. A bubble with no available parent is informational. Hover to see more of a long title, the app name and any tab or conversation number. Right-click a helper to see which worker it is helping. **Settle**, **Snooze** and **Archive** act on the chosen character. The dock prioritizes pending input across the window.

When OpenCode requests permission, its worker approaches with a green button in one paw and a red button in the other. Hover over the green button to see the action and its scope, then press it to allow that request once. The red button uses OpenCode’s reject action. Click the character to open its exact conversation for ordinary questions, longer permission prompts, or **Always allow**.

You can archive an individual visit. Empty launch screens, saved chat history and remote profiles do not spawn workers. Reports from an MCP client that only identifies the window are rejected when several active conversations could have sent them.

The T3 observer checks the launched profile’s local v2 status tables in read-only mode on a background thread. A change counter limits queries to times when the database has changed. The observer uses chat titles, run state, item categories and pending request types. It skips prompts, reasoning text, command arguments, tool results, replies and credentials. Work that stays on a linked environment or a different profile can still use [explicit activity reports](../platform/linux/mcp/README.md#report-a-job).

Set `PUFFIN_T3_EVENTS=0`, `PUFFIN_OPENCODE_EVENTS=0` or `PUFFIN_CODEX_EVENTS=0` before starting the Linux game to turn off an automatic integration. OpenCode uses a private, temporary plugin and a standalone process. It leaves an existing inline `OPENCODE_CONFIG_CONTENT` alone. The OpenCode and Codex CLI adapters check the versions installed by `platform/linux/install-agents.sh`. The optional MCP server follows `game.session.agent_tools_enabled` in [game.toml](../game/game.toml).

### Privacy and limits

The label shows the chat title when available and a short action. Pip’s activity panel can show file basenames. No commands, paths, question text or answers are copied onto the label. Recent activity and live question forms last for the turn. Normal chat history and replies still follow the project’s save rules. Avoid entering secrets. Secret fields and unsupported requests are declined. The question form grants no permission to run commands or change the selected sandbox. The agent may read project files even in read-only mode.

Tool reports can arrive faster than an animation. The worker shows a short sequence of recent actions. A question, cancellation or completion takes priority. Shutting down ends running work.

## Reproduce the checks

Run `bash scripts/launch/linux.sh --test-claude` to exercise the separate Terminal shortcut, resume, worker events and profile preservation with disposable local terminals. The fixture needs no provider credentials.

The opt-in `tests/game/claude_chat_test.gd` uses a real provider and makes billable requests. Use a disposable absolute `CLAUDE_CONFIG_DIR` with a `.puffin-qa` marker, a configured provider and a skill named `bay-sample`. Set `PUFFIN_CLAUDE_LIVE_QA=1`. Optionally set `PUFFIN_QA_MCP` to a fixture server name and `PUFFIN_QA_THREAD` to a test session ID that remembers the word STARFISH. Run the script with a graphical Godot build and the native bridge. On Mac pass `-- --verify-mac-window --native-desktop` after the Godot options. Use only test sessions as the script captures the chat and history panels.

Run these from a prepared [Linux checkout](Linux.md) with the managed CLIs installed and support for unprivileged user and network namespaces. The loopback tests use isolated fixtures and local provider responses. They need no account login.

```sh
bash scripts/launch/linux.sh --test-crew
bash scripts/launch/linux.sh --test-agent-visits
# For the WSL high-refresh renderer
bash scripts/launch/linux.sh --high-refresh --test-crew

# Test native tool events, reopening a minimized terminal and answering a form
bash scripts/launch/linux.sh --prepare
/usr/bin/python3 -I -B tests/linux/opencode_loopback.py --island
/usr/bin/python3 -I -B tests/linux/opencode_loopback.py --island-tabs
/usr/bin/python3 -I -B tests/linux/opencode_loopback.py --island-permission
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 -B tests/linux/mcp/test_server.py
```

The Codex fixture creates a brief, exercises search, carrying, reading and command execution, walks away and back, submits a paint choice in the form and confirms the trim colour in Pip's paws. The provider checks both answers on the original turn. `res://qa/worker_jobs_test.gd` covers chest ownership, leaving the room, temporary props and late clicks. `res://qa/visitor_door_test.gd` covers the door sounds, invitations, blocked entrances, multiple visitors and expired requests. The Linux workspace suite uses real T3 and Firefox windows to check a scrolling hologram and both outcomes of an MCP request.

### Frame timing

These [five-second samples](evidence/desktop/worker-measurements.json) used Godot 4.8, Forward+, 1600 × 960, 2× MSAA and an RTX 5090. The active case includes player movement and one worker following with a pending question. Startup, screenshots and movie encoding are outside each sample.

| Rendering path | Idle FPS | Following FPS | 95th percentile frame time while following |
| --- | ---: | ---: | ---: |
| Windows D3D12 with WSL Linux services | 160.04 | 160.04 | 6.91 ms |
| Linux Godot under WSLg with Dozen | 62.43 | 62.13 | 16.60 ms |

These are game frame rates on one development machine. They do not measure response time from a remote model, native Linux desktop performance or the cost of a busy island full of applications.

# Working agents

## Start work in your agent app

Choose a project with **M**, then open your configured agent from a computer or the **Launcher**. On Linux, press **F8** or **Ctrl + Alt + A** to find T3 Code, Codex CLI, Claude Code and OpenCode. Send prompts, select models and resume conversations inside the app. Agents that report activity can appear as characters on your island. Click a character or press **E** nearby to return to its conversation.

## Recognize a worker

| Job | Default character | What to look for |
| --- | --- | --- |
| Codex CLI | Arctic fox | Pointed ears, white tail and a blue shirt with `>_` |
| Claude Code | Puffin | Orange beak, sailor cap and field notebook |
| OpenCode | Red panda | Ringed tail, rust cheeks and a white square on a dark sweater |
| T3 Code | Lilac rabbit | One folded ear, a cotton tail and a purple T3 sweater |

T3 Code and OpenCode can give a conversation a different animal when they report its model. Look for the barn owl with a compass and field pockets, or the axolotl with a waterproof radio and a hydrophone. Hover over a worker’s label to see its full model and harness when available. Click a root agent to open its conversation. A subagent’s bubble opens its parent conversation when the app can confirm the destination.

Open **Settings → Agent characters** to choose which animals represent your agents. Pick an app and a detected model or enter the full model ID. **Any model** sets a default for the app. Use **Runtime** to distinguish agents using different runtimes inside the same app. Right-click a worker and choose **Assign character…** to start with that worker’s details.

Select one character for a fixed appearance or several for a random pick when a worker arrives. The island prefers characters that are free for that rule. Exact model rules take priority over app defaults. Within either match, a specific runtime takes priority over **Any runtime**. The rules are saved with the island profile and each worker keeps its character for the visit.

## Claude Code

Choose **Claude Code** in the Linux launcher or select it from **F8** on Linux or macOS. It opens an interactive terminal using the installed CLI and the selected project's folder. Use Claude Code's own session picker to resume work. Configure and sign in to Claude Code under the OS account that runs Puffin Bay. In WSL, use the Linux account.

Game-hosted terminals add temporary [Claude Code hooks](https://code.claude.com/docs/en/hooks) for the current launch. They report activity names and short-lived worker identifiers. Prompts, tool arguments, file paths and replies stay out of the island’s activity feed. Set `PUFFIN_CLAUDE_EVENTS=0` before starting the game to disable these hooks. The CLI also runs if Python 3 is unavailable or a policy blocks hooks, with no visitor updates. On Mac, the native desktop option opens Terminal directly, without tracking its activity.

## Manage a visit

Press **Esc** to return to the island after starting a job. New visitors arrive in a swirl of light when the island is visible.

Between work stops, visitors take unhurried walks to different parts of the island. They pause at gardens and other landmarks, sit on free benches while working, and sometimes follow a butterfly or shorebird for a short distance.

When you go inside, a visitor following you knocks and rings the bell. Choose **Let in** to invite that visitor through the doorway or **Not now** to leave them outside. Any question stays open either way. You can still answer in the conversation. Each visitor needs a separate invitation each time you enter a room.

Click a visitor or their label to see just that agent’s window. It opens centered at up to 80% of the workspace width. The title-bar maximize button expands it when you need more room. **Esc** returns you to the island. Use the dock to go back to the usual window layout. Other apps keep their places and continue working.

Subagents leave automatically when their turns end. A finished root agent waits with **Done** on its bubble. Puffin Bay counts a reply as seen after you view its conversation for about half a second. Root agents say goodbye when you leave the conversation after reading. A follow-up keeps the same visitor, even if the goodbye has started.

Right-click a visitor or their label for these controls.

| Action | What happens |
| --- | --- |
| **Follow me** | The visitor walks with you around obstacles and travels between islands with you. They stay after you read their reply. **Settle** and **Snooze** pause following. Choose **Stop following** to end it. |
| **Settle** | The visitor walks aside, sits down and waits quietly. Click to open the conversation or right-click and choose **Resume**. |
| **Snooze for 10 minutes** | The visitor waits to the side until the timer ends. A pending question brings them back. You can resume early. |
| **Archive** | Dismiss this visit. The task continues and its conversation stays available in its agent app. A new task can bring the visitor back. |

## Browser work

To watch T3 Code research something, ask it to **use its built-in preview browser**. Minimize T3 Code or press **Esc** to return to the island. The rabbit sits down and raises a paw when the first live page arrives. The glass follows the controlled page, including scrolling and video. A small pointer and a pulsing ring mark moves and clicks reported by T3. The paw gestures are animation only. A search that returns text alone keeps the worker typing with the chair packed.

Everyone looking at the island can see the projected page. The managed Linux T3 app shares only the agent-controlled browser guest of a matching live thread. Switching away from the guest, taking manual control, a pending question or the end of the turn clears the image. To keep the rabbit but disable this automatic projection, set `PUFFIN_T3_PREVIEW=0` before starting the game.

Other agents can [link a dedicated Chrome or Firefox window](../platform/linux/mcp/README.md#report-a-job) on their Linux desk. The linked window stays visible on the hologram when you switch focus. Minimizing or closing that browser, unlinking it or ending the job clears the image. The glass is view-only. Interact with the page in its browser.

Automatic capture is specific to the local Electron build pinned by `platform/linux/install-t3.sh`. The bridge checks its launcher and main bundle, then loads a temporary adapter for that launch. It leaves the installation unchanged. Only the webview's latest frame is kept for display, at up to 800 × 512 and eight updates per second. No preview frames go into the island save or the MCP. Remote streams and unrecognized builds can use an explicit browser link.

## When someone needs you

A worker runs over only for pending input. A gold label identifies the worker without taking over the keyboard.

- Click the gold label or select the worker to reopen its app window. Answer questions and review detailed permission requests inside the app.
- A supported app can show a quick accept or decline choice in a worker's paws. Hover over a button to read the request and release on it to choose. A managed agent can also ask for a decision using `puffin_confirm`.

## Which activities reach the island

| Source | When a worker appears | Where talking takes you |
| --- | --- | --- |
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

Local MCP panel controls start allowed each play session. Use **Settings → Integrations → Agent access** to turn them off for the current session. Engine log sharing is opt-in on the same panel.

The worker label shows the conversation title when available and a short action. Prompts, file paths, command arguments and replies stay in the app.

Tool reports can arrive faster than an animation. The worker shows a short sequence of recent actions. A question, cancellation or completion takes priority. Shutting down ends running work.

## Reproduce the checks

Run `bash scripts/launch/linux.sh --test-claude` to exercise the separate Terminal shortcut, resume, worker events and profile preservation with disposable local terminals. The fixture needs no provider credentials.


Run these from a prepared [Linux checkout](Linux.md) with the managed CLIs installed and support for unprivileged user and network namespaces. The loopback tests use isolated fixtures and local provider responses. They need no account login.

```sh
bash scripts/launch/linux.sh --test-agent-visits

# Test native tool events, reopening a minimized terminal and answering a form
bash scripts/launch/linux.sh --prepare
/usr/bin/python3 -I -B tests/linux/opencode_loopback.py --island
/usr/bin/python3 -I -B tests/linux/opencode_loopback.py --island-tabs
/usr/bin/python3 -I -B tests/linux/opencode_loopback.py --island-permission
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 -B tests/linux/mcp/test_server.py
```

`res://qa/worker_jobs_test.gd` covers chest ownership, leaving the room, temporary props and late clicks. `res://qa/visitor_door_test.gd` covers door sounds, invitations, blocked entrances and multiple visitors. The Linux workspace suite uses real T3 and Firefox windows to check a scrolling hologram and both outcomes of an MCP request.

### Frame timing

These [five-second samples](evidence/desktop/worker-measurements.json) used Godot 4.8, Forward+, 1600 × 960, 2× MSAA and an RTX 5090. The active case includes player movement and one worker following with a pending question. Startup, screenshots and movie encoding are outside each sample.

| Rendering path | Idle FPS | Following FPS | 95th percentile frame time while following |
| --- | ---: | ---: | ---: |
| Windows D3D12 with WSL Linux services | 160.04 | 160.04 | 6.91 ms |
| Linux Godot under WSLg with Dozen | 62.43 | 62.13 | 16.60 ms |

These are game frame rates on one development machine. They do not measure response time from a remote model, native Linux desktop performance or the cost of a busy island full of applications.

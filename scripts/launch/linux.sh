#!/usr/bin/env bash
# Source launcher for native Linux and WSLg. Windows imports and saves are
# deliberately separate. All runtime files are disposable except user://.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"
if [[ ${XDG_CURRENT_DESKTOP:-} == Nooken ]]; then
  export NOOKEN_DEDICATED_DESKTOP="${NOOKEN_DEDICATED_DESKTOP:-1}"
fi
export NOOKEN_INSTALLER="$repo/platform/linux/install.sh"
export NOOKEN_AGENT_TUTORIAL="$repo/platform/linux/agents/tutorial_setup.py"
export NOOKEN_MCP_COMMAND="$repo/platform/linux/mcp/launch.sh"
host=0
if [[ ${1:-} == --high-refresh ]]; then
  host=1
  shift
fi
if [[ ${1:-} == --mcp ]]; then
  # Kept for old shortcuts. The game setting game.session.agent_tools_enabled
  # in game/game.toml now owns the local agent tools.
  shift
  echo "Agent tools follow game.session.agent_tools_enabled in game/game.toml. The --mcp flag is no longer needed."
fi
sandbox=0
if [[ ${1:-} == --white-sandbox ]]; then
  sandbox=1
  shift
  if [[ -n ${WSL_DISTRO_NAME:-} ]]; then
    # Keep the source on WSL's Linux filesystem before starting Cargo.
    case "$(findmnt --noheadings --output FSTYPE --target "$repo" 2>/dev/null || :)" in
      9p|drvfs)
        echo "Open White Sandbox from a WSL Linux checkout such as ~/src/nooken-hub/nooken." >&2
        exit 2
        ;;
    esac
  fi
fi
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
export NOOKEN_PROJECT="${NOOKEN_SOURCE_PROJECT:-$repo}"
export NOOKEN_CODEX_EVENTS="${NOOKEN_CODEX_EVENTS:-1}"
export NOOKEN_OPENCODE_EVENTS="${NOOKEN_OPENCODE_EVENTS:-1}"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/nooken"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$cache/target}"
managed=${NOOKEN_PLAYER_BUILD:-}
prepared=${NOOKEN_PLAYER_PREPARED:-}
if [[ -z ${NOOKEN_BUILD_REVISION:-} ]]; then
  export NOOKEN_BUILD_REVISION="$(git rev-parse --verify HEAD 2>/dev/null || :)"
fi
if [[ -z $managed ]]; then
  export NOOKEN_GAME_CONFIG_SOURCE="${NOOKEN_GAME_CONFIG_SOURCE:-$repo/game/game.toml}"
fi
if (( host )); then
  # Never replace the .so, game assets or rendering settings of a WSLg run.
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/nooken-fast/nooken"
fi
renderer_cache="$cache"
if (( sandbox )); then
  # Keep the running island's prepared project and session lock independent.
  cache="$cache/white-sandbox"
fi
game="${managed:-$cache}/island"
compositor=${NOOKEN_COMPOSITOR_BUILD:-${managed:-$cache}/compositor}
source scripts/launch/wayland-engine.sh
cached_engine="$renderer_cache/wayland-engine/godot-4.8"
engine_role=editor
packaged_engine="${managed:+$managed/engine/godot}"
if (( sandbox )); then
  # A Windows shortcut may start a source checkout with no Godot on PATH.
  # Use the existing Linux player's engine and toolchain in that case.
  player_home="${NOOKEN_PLAYER_HOME:-$HOME/.local/opt/nooken/player}"
  if [[ -z $packaged_engine ]]; then
    packaged_engine="$player_home/current/build/engine/godot"
    if [[ ! -x $packaged_engine ]]; then packaged_engine="$player_home/engine/godot"; fi
  fi
  if [[ -z ${RUSTUP_TOOLCHAIN:-} && -s "$player_home/rust-toolchain" ]]; then
    export RUSTUP_TOOLCHAIN="$(<"$player_home/rust-toolchain")"
  fi
fi
if (( host )); then
  cached_engine=""
elif [[ -n $managed && $prepared == 1 ]]; then
  # This is still an unpacked project. Keep the stock fragments and
  # game.local.toml under res:// even when Godot is a release template.
  export NOOKEN_GAME_CONFIG_SOURCE="${NOOKEN_GAME_CONFIG_SOURCE:-res://game.toml}"
  # Update smoke must boot the same engine as play. The dedicated QA
  # modes use editor facilities, including the debug-only picker sandbox.
  engine_role=player
  for arg in "$@"; do
    case $arg in
      --) break ;;
      --prepare|--test-*|--walk|--verify-island|--editor|-e|--project-manager|-p|--import|--export-*)
        engine_role=editor
        break ;;
    esac
  done
fi
godot=$(nooken_choose_engine "$cached_engine" "$packaged_engine" "$engine_role")
profile="${NOOKEN_PROFILE:-release}"
case "$profile" in
  debug) build_flags=() ;;
  release) build_flags=(--release) ;;
  *) echo "Set NOOKEN_PROFILE to debug or release." >&2; exit 2 ;;
esac
private_build=0
if [[ -n $managed && ${1:-} == --prepare || ${1:-} == --update-smoke ]]; then
  private_build=1
fi
if (( !private_build )) && [[ -z "${WAYLAND_DISPLAY:-}" || -z "${XDG_RUNTIME_DIR:-}" ]]; then
  echo "Start inside a Wayland desktop or a WSLg session." >&2
  exit 2
fi
if ! command -v "$godot" >/dev/null; then
  echo "Install Godot 4.8 or set GODOT to the Linux executable." >&2
  exit 2
fi
mkdir -p "$cache"
# Keep the lock in this shell. An app or tray process may outlive the game.
if (( !private_build )); then
  exec 9>"$cache/session.lock"
  flock -n 9 || { echo "Nooken is already building or running."; exit 1; }
fi

# A running supervisor from before the layout change validates its MCP path
# before it can activate this release. Link the current MCP directory for that boot.
if [[ -n ${NOOKEN_UPDATE_SCRIPT:-} && -f "$repo/.revision" ]]; then
  if [[ $NOOKEN_UPDATE_SCRIPT == "$repo/linux/player.py" && ! -e "$repo/linux/mcp" ]]; then
    mkdir -p -- "$repo/linux"
    ln -sT -- ../platform/linux/mcp "$repo/linux/mcp"
  fi
  export NOOKEN_UPDATE_SCRIPT="$repo/scripts/launch/player.py"
fi

# The Windows mount can be very slow for imports. Keep imported assets and
# the Linux .so files in a dedicated, locally generated project.
if [[ $prepared != 1 ]]; then
  if [[ ! -d "$game" ]]; then
    mkdir -p "$game"
    touch "$game/.nooken-runtime"
  fi
  [[ -f "$game/.nooken-runtime" && ! -L "$game" && -f game/project.godot ]] || {
    echo "Unexpected runtime folder at $game" >&2; exit 1;
  }
  rsync -rt --delete --exclude='/.nooken-runtime' --exclude='/.godot/' --exclude='/bin/' \
    --exclude='/game.local.toml' --exclude='/config.d/*.local.toml' \
    --exclude='/export_credentials.cfg' --exclude='/export_presets.cfg' \
    --exclude='/plugins/external/' --exclude='/qa/' --exclude='/nooken-tutorial.zip' game/ "$game/"
  stage_qa="${NOOKEN_STAGE_QA:-0}"
  typing_qa=0
  if [[ ${1:-} == --test-typing || ${1:-} == --test-desktop-load ||
        ( ${1:-} == --prepare && ${2:-} == --with-typing ) ]]; then typing_qa=1; fi
  if [[ ${1:-} == --test-* || ${1:-} == --walk || $typing_qa == 1 ]]; then stage_qa=1; fi
  plugins=all
  if (( sandbox )); then plugins=none; fi
  bash scripts/stage-extras.sh "$game" "${NOOKEN_EXTERNAL_PLUGINS:-$plugins}" "$stage_qa"
  mkdir -p "$game/bin"
  cargo build --locked --manifest-path platform/linux/lock/Cargo.toml "${build_flags[@]}"
  install -m 755 "$CARGO_TARGET_DIR/$profile/nooken-lock" "$game/bin/nooken-lock"
  cargo build --locked --manifest-path platform/linux/desktop/outputs/Cargo.toml "${build_flags[@]}"
  install -m 755 "$CARGO_TARGET_DIR/$profile/nooken-outputs" "$game/bin/"
  cargo build --locked --manifest-path platform/linux/mcp/Cargo.toml --bins "${build_flags[@]}"
  install -m 755 "$CARGO_TARGET_DIR/$profile/nooken-mcp" "$game/bin/"
  if [[ ${1:-} == --test-opencode-pacing ]]; then build_flags+=(--features opencode-qa); fi
  if (( typing_qa )); then build_flags+=(--features typing-qa); fi
  cargo build --locked --manifest-path platform/linux/bridge/Cargo.toml "${build_flags[@]}"
  install -m 755 "$CARGO_TARGET_DIR/$profile/libgameos_bridge.so" "$game/bin/"
  make --no-print-directory -C platform/linux/compositor OUT="$compositor"
fi
export NOOKEN_COMPOSITOR_LIBRARY="$compositor/libnooken_wayland.so"
[[ -s $NOOKEN_COMPOSITOR_LIBRARY && -s "$game/bin/libgameos_bridge.so" ]] || {
  echo "Nooken's Linux libraries are missing." >&2; exit 1;
}
[[ -x "$game/bin/nooken-mcp" ]] || {
  echo "Nooken's Linux agent tools are missing." >&2; exit 1;
}
export NOOKEN_MCP_BINARY="$(realpath -- "$game/bin/nooken-mcp")"
export NOOKEN_LOCK_PROGRAM="$game/bin/nooken-lock"
if (( !private_build && !sandbox )) && [[ -z ${WSL_DISTRO_NAME:-} && -x $NOOKEN_LOCK_PROGRAM && ${1:-} != --prepare &&
  ${1:-} != --test-* && ${1:-} != --walk ]]; then
  bash platform/linux/lock/install-command.sh "$NOOKEN_LOCK_PROGRAM"
fi

# WSLg already supplies Windows audio. Some launches through a shortcut
# miss the Pulse socket environment, leaving Chrome with no microphone.
if [[ -S /mnt/wslg/PulseServer && -z ${PULSE_SERVER:-} ]]; then
  export PULSE_SERVER=unix:/mnt/wslg/PulseServer
fi

# Scope the WSLg driver to the game. Native Linux uses its own Vulkan ICD.
opts=(--path "$game")
renderer="${NOOKEN_RENDERER:-auto}"
wslg=0
unset NOOKEN_WSLG NOOKEN_DOZEN
if (( host )); then
  source platform/linux/presenter/launch.sh
  build_presenter
elif [[ -e /dev/dxg && -d /mnt/wslg ]]; then
  wslg=1
  export NOOKEN_WSLG=1
  icd="$renderer_cache/dzn/local/share/vulkan/icd.d/dzn_icd.x86_64.json"
  if [[ $renderer != gl && $renderer != system && -s "$icd" && -s "$renderer_cache/dzn/local/lib/libvulkan_dzn.so" &&
        -s "$renderer_cache/dzn/local/.nooken-revision" ]]; then
    export VK_DRIVER_FILES="$icd" NOOKEN_DOZEN=1
    # Only WSLg + the private Dozen build uses these shared-memory shortcuts.
    export NOOKEN_DIRECT_WAYLAND="${NOOKEN_DIRECT_WAYLAND:-1}"
    export NOOKEN_DZN_FAST_PRESENT="${NOOKEN_DZN_FAST_PRESENT:-1}"
    opts+=(--gpu-index "${NOOKEN_GPU:-0}")
  elif [[ $renderer == auto ]]; then
    echo "Using WSLg OpenGL. For Forward+ run bash platform/linux/build-dzn.sh." >&2
    renderer=gl
  fi
elif [[ $renderer == auto ]] && nooken_software_virtio_only; then
  echo "Using OpenGL for unaccelerated VirtIO graphics." >&2
  renderer=gl
fi
nooken_export_engine_features "$godot"
case "$renderer" in
  auto|forward|system) opts+=(--rendering-method forward_plus --rendering-driver vulkan) ;;
  gl)
    if [[ $wslg == 1 ]]; then export GALLIUM_DRIVER="${GALLIUM_DRIVER:-d3d12}"; fi
    opts+=(--rendering-method gl_compatibility --rendering-driver opengl3)
    ;;
  *) echo "Set NOOKEN_RENDERER to auto, forward, system or gl." >&2; exit 2 ;;
esac
build_cache=${managed:-$cache}
if [[ $prepared != 1 ]] && {
  [[ ! -s "$game/.godot/extension_list.cfg" || "${NOOKEN_IMPORT:-}" == 1 || ! -f "$build_cache/imported" ||
      "$game/.nooken-extras" -nt "$build_cache/imported" ]] ||
  [[ -n "$(find "$game" -name .godot -prune -o -name bin -prune -o -type f -newer "$build_cache/imported" -print -quit 2>/dev/null || :)" ]];
}; then
  echo "Importing island assets with Linux Godot…"
  "$godot" "${opts[@]}" --headless --import 9>&- >"$build_cache/import.log" 2>&1 || { tail -50 "$build_cache/import.log" >&2; exit 1; }
  if grep -qE '^(SCRIPT ERROR|ERROR):' "$build_cache/import.log"; then
    grep -m 12 -E '^(SCRIPT ERROR|ERROR):' "$build_cache/import.log" >&2
    exit 1
  fi
  touch "$build_cache/imported"
fi
if (( host )); then
  /usr/bin/python3 -B platform/linux/presenter/pack.py "$cache" "$godot"
  opts=()
fi
if [[ ${1:-} == --prepare ]]; then exit 0; fi
if [[ ${1:-} == --update-smoke ]]; then
  "$godot" "${opts[@]}" --headless --audio-driver Dummy --script "$repo/tests/game/update_smoke.gd" 9>&-
  exit $?
fi
if (( !host )) && [[ ${1:-} == --verify-island ]]; then
  "$godot" "${opts[@]}" --display-driver wayland -- "$@" 9>&-
  exit $?
fi
if [[ ${1:-} == --test-file-interactions ]]; then
  (( !host )) || { echo "Use the native Linux player for this test." >&2; exit 2; }
  shift
  umask 077
  NOOKEN_WORKSPACE_QA=$(mktemp -d "$cache/file-actions.XXXXXXXX")
  export NOOKEN_WORKSPACE_QA NOOKEN_QA_PROFILES="$NOOKEN_WORKSPACE_QA/profiles"
  export XDG_DATA_HOME="$NOOKEN_WORKSPACE_QA/data" XDG_CONFIG_HOME="$NOOKEN_WORKSPACE_QA/config"
  export XDG_CACHE_HOME="$NOOKEN_WORKSPACE_QA/cache" XDG_STATE_HOME="$NOOKEN_WORKSPACE_QA/state"
  echo "Test directory $NOOKEN_WORKSPACE_QA"
  "$godot" "${opts[@]}" --display-driver wayland --audio-driver Dummy --script res://qa/file_interactions_test.gd -- "$@" 9>&-
  exit $?
fi
if [[ ${1:-} == --test-wechat ]]; then
  (( !host )) || { echo "Use the native Linux player for this test." >&2; exit 2; }
  shift
  umask 077
  export NOOKEN_WORKSPACE_QA
  NOOKEN_WORKSPACE_QA=$(mktemp -d "$cache/workspace.XXXXXXXX")
  export XDG_DATA_HOME="$NOOKEN_WORKSPACE_QA/data" XDG_CONFIG_HOME="$NOOKEN_WORKSPACE_QA/config"
  export XDG_CACHE_HOME="$NOOKEN_WORKSPACE_QA/cache" XDG_STATE_HOME="$NOOKEN_WORKSPACE_QA/state"
  mkdir -p "$XDG_DATA_HOME/applications" "$NOOKEN_WORKSPACE_QA/bin"
  install -m 700 tests/linux/wechat_window.py "$NOOKEN_WORKSPACE_QA/bin/wechat"
  cat > "$XDG_DATA_HOME/applications/nooken-wechat-test.desktop" <<EOF
[Desktop Entry]
Name=QA WeChat
Type=Application
Exec="$NOOKEN_WORKSPACE_QA/bin/wechat"
EOF
  touch "$NOOKEN_WORKSPACE_QA/wechat-resize.fixture"
  echo "Test directory $NOOKEN_WORKSPACE_QA"
  "$godot" "${opts[@]}" --display-driver wayland --audio-driver Dummy --resolution 1920x1080 \
    --script res://qa/wechat_resize_test.gd -- --desktop-lab "$@" 9>&-
  exit $?
fi
if [[ ${1:-} == --test-tutorial || ${1:-} == --test-launch ]]; then
  (( !host )) || { echo "Use the native Linux player for this test." >&2; exit 2; }
  suite=$1
  shift
  umask 077
  export NOOKEN_QA_PROFILES
  NOOKEN_QA_PROFILES=$(mktemp -d "$cache/${suite#--test-}.XXXXXX")
  echo "Test directory $NOOKEN_QA_PROFILES"
  export XDG_DATA_HOME="$NOOKEN_QA_PROFILES/data" XDG_CONFIG_HOME="$NOOKEN_QA_PROFILES/config"
  export XDG_STATE_HOME="$NOOKEN_QA_PROFILES/state" XDG_CACHE_HOME="$NOOKEN_QA_PROFILES/cache"
  export NOOKEN_T3_EVENTS=0 NOOKEN_OPENCODE_EVENTS=0 NOOKEN_CODEX_EVENTS=0
  # Launch tests run the real player. Its agent tools follow the game setting,
  # so the test config patch keeps the local inbox out of the user's runtime.
  printf '[game.session]\nagent_tools_enabled = false\n' > "$NOOKEN_QA_PROFILES/agent-tools.toml"
  export NOOKEN_GAME_CONFIG="$NOOKEN_QA_PROFILES/agent-tools.toml"
  if [[ $suite == --test-launch ]]; then
    # Measure the permanent village, including the first room entry. The
    # separate tutorial suite starts on the practice island without a house.
    printf 'tutorial_enabled = false\n' >> "$NOOKEN_GAME_CONFIG"
    "$godot" "${opts[@]}" --display-driver wayland --audio-driver Dummy "$@" \
      --script res://qa/launch_test.gd -- --desktop-lab --capture-launch 9>&-
    exit $?
  fi
  export NOOKEN_FIREFOX_PROFILE="$NOOKEN_QA_PROFILES/firefox"
  mkdir -p "$NOOKEN_FIREFOX_PROFILE"
  for pass in onboarding first resume completed legacy skip skipped; do
    "$godot" "${opts[@]}" --display-driver wayland --audio-driver Dummy "$@" \
      --script res://qa/tutorial_test.gd -- --desktop-lab --test-tutorial "$pass" 9>&-
  done
  (
    # Run the real terminal and MCP in a private runtime with a fixture CLI.
    # Keep the parent desktop socket available by its absolute name.
    export NOOKEN_AGENT_TEST_FIXTURE="$NOOKEN_QA_PROFILES/agent-fixture"
    mkdir -p "$NOOKEN_AGENT_TEST_FIXTURE/bin"
    install -m 700 "$repo/tests/linux/agent_tutorial_provider.py" "$NOOKEN_AGENT_TEST_FIXTURE/bin/codex"
    case "$WAYLAND_DISPLAY" in /*) ;; *) export WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY";; esac
    # Nested Wayland sockets have a short Unix socket path limit.
    agent_test_runtime=$(mktemp -d /tmp/pb-agent.XXXXXXXX)
    trap 'rm -rf -- "$agent_test_runtime"' EXIT
    printf '%s\n' "$agent_test_runtime" > "$NOOKEN_AGENT_TEST_FIXTURE/runtime"
    export XDG_RUNTIME_DIR="$agent_test_runtime"
    export PATH="$NOOKEN_AGENT_TEST_FIXTURE/bin:$PATH"
    printf '[game.session]\nagent_tools_enabled = true\n' > "$NOOKEN_AGENT_TEST_FIXTURE/game.toml"
    export NOOKEN_GAME_CONFIG="$NOOKEN_AGENT_TEST_FIXTURE/game.toml"
    "$godot" "${opts[@]}" --display-driver wayland --audio-driver Dummy "$@" \
      --script res://qa/tutorial_test.gd -- --desktop-lab --test-tutorial agents 9>&-
  )
  exit 0
fi
if [[ ${1:-} == --test-audio || ${1:-} == --test-pdf || ${1:-} == --test-share || ${1:-} == --test-graphics || ${1:-} == --test-system || ${1:-} == --test-watch || ${1:-} == --test-visor || ${1:-} == --test-interapp || ${1:-} == --test-surfaces || ${1:-} == --test-cursor || ${1:-} == --test-typing || ${1:-} == --test-desktop-load || ${1:-} == --test-opencode-pacing || ${1:-} == --test-files || ${1:-} == --test-claude || ${1:-} == --test-app-drop || ${1:-} == --test-t3-crew || ${1:-} == --test-agent-visits || ${1:-} == --test-pacing || ${1:-} == --test-focus || ${1:-} == --test-shortcuts || ${1:-} == --test-niri || ${1:-} == --test-apps || ${1:-} == --test-launcher || ${1:-} == --test-controls || ${1:-} == --test-workspace || ${1:-} == --test-profiles || ${1:-} == --test-windows || ${1:-} == --test-screen-layout || ${1:-} == --test-gust || ${1:-} == --test-hud || ${1:-} == --test-keybindings ]]; then
  suite=$1
  shift
  umask 077
  export NOOKEN_WORKSPACE_QA
  NOOKEN_WORKSPACE_QA=$(mktemp -d "$cache/workspace.XXXXXX")
  echo "Test directory $NOOKEN_WORKSPACE_QA"
  export NOOKEN_FIREFOX_PROFILE="$NOOKEN_WORKSPACE_QA/firefox"
  export NOOKEN_PROJECT="$NOOKEN_WORKSPACE_QA/empty"
  mkdir -p "$NOOKEN_PROJECT" "$NOOKEN_WORKSPACE_QA"/{t3-home,bin,config,cache,data,home}
  /usr/bin/python3 -B - "$NOOKEN_WORKSPACE_QA" "$suite" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, 'tests/linux/compositor')
from test_browser import PREFS, PAGE, SCROLL_PAGE
base = Path(sys.argv[1])
profile = base / 'firefox'
profile.mkdir()
if sys.argv[2] in ('--test-windows', '--test-shortcuts'):
    from test_browser import FOCUSED_SCROLL_PAGE
    SCROLL_PAGE = FOCUSED_SCROLL_PAGE
elif sys.argv[2] == '--test-pacing':
    PAGE = SCROLL_PAGE + Path('tests/linux/pacing.html').read_text()
elif sys.argv[2] in ('--test-typing', '--test-desktop-load'):
    PAGE = Path('tests/linux/typing.html').read_text()
elif sys.argv[2] in ('--test-interapp', '--test-surfaces'):
    PAGE = Path('tests/linux/surfaces.html').read_text()
elif sys.argv[2] == '--test-cursor':
    from test_browser import cursor_page
    PAGE = cursor_page(base)
elif sys.argv[2] == '--test-files':
    PAGE = Path('tests/linux/upload.html').read_text()
elif sys.argv[2] == '--test-share':
    PAGE = Path('tests/linux/screen_share.html').read_text()
elif sys.argv[2] == '--test-apps':
    from test_browser import PICTURE
    SCROLL_PAGE += PICTURE
(base / 'page.html').write_text(PAGE)
(base / 'second.html').write_text(SCROLL_PAGE)
(profile / 'user.js').write_text(PREFS + '\nuser_pref("browser.startup.page", 1);\nuser_pref("browser.startup.homepage", "' + (base / 'page.html').as_uri() + '");\n')
PY
  if [[ $suite == --test-apps ]]; then
    ffmpeg -nostdin -hide_banner -loglevel error -f lavfi -i 'testsrc2=size=480x270:rate=25' \
      -c:v libvpx -b:v 1M -t 8 "$NOOKEN_WORKSPACE_QA/video.webm"
  fi
  case "$suite" in
    --test-files|--test-apps|--test-surfaces)
      /usr/bin/python3 -B - "$NOOKEN_WORKSPACE_QA" "$repo/tests/linux/file_picker_portal.py" <<'PYPORTAL'
from pathlib import Path
import shlex
import sys
root = Path(sys.argv[1])
services = root / "data/dbus-1/services"
services.mkdir(parents=True)
command = shlex.join(["/usr/bin/python3", "-I", "-B", sys.argv[2], str(root)])
(services / "org.freedesktop.portal.Desktop.service").write_text(
    "[D-BUS Service]\nName=org.freedesktop.portal.Desktop\nExec=" + command + "\n")
PYPORTAL
      ;;
  esac
  export PATH="$NOOKEN_WORKSPACE_QA/bin:$PATH"
  export NOOKEN_VERIFY_AGENTS=0
  if [[ ${1:-} == --agents ]]; then
    shift
    export NOOKEN_VERIFY_AGENTS=1
    install -m 700 platform/linux/check-agents.sh "$NOOKEN_WORKSPACE_QA/bin/nookencheck"
  fi
  case "$suite" in
    --test-pdf|--test-share|--test-audio)
      (( !host )) || { echo "Use the native Linux player for this test." >&2; exit 2; }
      export NOOKEN_QA_PROFILES="$NOOKEN_WORKSPACE_QA/profiles"
      mkdir -p "$NOOKEN_QA_PROFILES"
      export XDG_DATA_HOME="$NOOKEN_WORKSPACE_QA/data" XDG_CONFIG_HOME="$NOOKEN_WORKSPACE_QA/config"
      if [[ $suite == --test-audio ]]; then
        command -v google-chrome-stable >/dev/null && /usr/bin/pactl info >/dev/null || {
          echo "Install Google Chrome and connect pactl to a PulseAudio or PipeWire session." >&2
          exit 2
        }
        opts+=(--script res://qa/linux_audio_test.gd --resolution 1600x960 --audio-driver Dummy)
      elif [[ $suite == --test-share ]]; then
        [[ -x "$compositor/nooken-share" && -x /usr/bin/pipewire ]] || {
          echo "Build the sharing helper with PipeWire development files and install PipeWire." >&2
          exit 2
        }
        opts+=(--script res://qa/screen_share_test.gd --resolution 1600x960 --audio-driver Dummy)
      else
        opts+=(--script res://qa/linux_pdf_test.gd --audio-driver Dummy)
      fi
      ;;
    --test-workspace) opts+=(--script res://qa/linux_workspace.gd --audio-driver Dummy);;
    --test-profiles) opts+=(--script res://qa/computer_profiles.gd --audio-driver Dummy);;
    --test-windows)
      # This suite drags title bars and reads the captions on ten live windows.
      export NOOKEN_GAME_CONFIG="$NOOKEN_WORKSPACE_QA/game.local.toml"
      printf '[desktop.windows]\nshow_title_bar = true\n' > "$NOOKEN_GAME_CONFIG"
      opts+=(--script res://qa/managed_windows.gd);;
    --test-screen-layout) opts+=(--script res://qa/screen_layout_test.gd --audio-driver Dummy);;
    --test-gust) opts+=(--script res://qa/gust_test.gd --audio-driver Dummy);;
    --test-hud|--test-keybindings)
      (( !host )) || { echo "Use the native Linux player for this test." >&2; exit 2; }
      export XDG_DATA_HOME="$NOOKEN_WORKSPACE_QA/data" XDG_CONFIG_HOME="$NOOKEN_WORKSPACE_QA/config"
      export XDG_CACHE_HOME="$NOOKEN_WORKSPACE_QA/cache" XDG_STATE_HOME="$NOOKEN_WORKSPACE_QA/state"
      if [[ $suite == --test-keybindings && ( ${NOOKEN_WSLG:-} == 1 || -n ${WSL_DISTRO_NAME:-} ) ]]; then
        echo "Keyboard customization is available on native Linux. Use --test-shortcuts under WSLg." >&2
        exit 2
      fi
      if [[ $suite == --test-keybindings ]]; then opts+=(--script res://qa/keybindings_test.gd)
      else opts+=(--script res://qa/hud_shortcuts_test.gd); fi
      ;;
    --test-graphics|--test-system|--test-watch|--test-visor|--test-interapp|--test-surfaces|--test-cursor|--test-apps|--test-launcher|--test-controls|--test-shortcuts|--test-niri|--test-focus|--test-pacing|--test-typing|--test-desktop-load|--test-opencode-pacing|--test-files|--test-claude|--test-app-drop|--test-agent-visits|--test-t3-crew)
      (( !host )) || { echo "Use the native Linux player for this test." >&2; exit 2; }
      export XDG_DATA_HOME="$NOOKEN_WORKSPACE_QA/data" XDG_CONFIG_HOME="$NOOKEN_WORKSPACE_QA/config"
      if [[ $suite == --test-opencode-pacing || $suite == --test-agent-visits ]]; then
        NOOKEN_QA_OPENCODE_EXE=$(realpath "$(type -P opencode)") || exit 2
        if [[ -x "$HOME/.local/opt/nooken/foot/launch" ]]; then
          mkdir -p "$NOOKEN_WORKSPACE_QA/home/.local/opt/nooken"
          ln -s "$HOME/.local/opt/nooken/foot" "$NOOKEN_WORKSPACE_QA/home/.local/opt/nooken/foot"
        fi
        export NOOKEN_QA_OPENCODE_EXE NOOKEN_OPENCODE_EVENTS=0 HOME="$NOOKEN_WORKSPACE_QA/home" XDG_STATE_HOME="$NOOKEN_WORKSPACE_QA/state"
        install -m 700 tests/linux/opencode_pacing.sh "$NOOKEN_WORKSPACE_QA/bin/opencode"
        hash -r
        [[ $(type -P opencode) == "$NOOKEN_WORKSPACE_QA/bin/opencode" ]] || exit 2
        if [[ $suite == --test-agent-visits ]]; then
          opts+=(--script res://qa/agent_visits.gd --audio-driver Dummy)
        else
          opts+=(--script res://qa/opencode_pacing.gd --audio-driver Dummy)
        fi
      elif [[ $suite == --test-desktop-load ]]; then
        command -v google-chrome-stable >/dev/null && command -v mousepad >/dev/null || {
          echo "Install Chrome and Mousepad to run the mixed desktop test." >&2; exit 2
        }
        if [[ -z ${NOOKEN_PERF_BROWSER_URL:-} ]]; then
          load_log="$NOOKEN_WORKSPACE_QA/browser-load.log"
          python3 scripts/performance/browser_load.py --serve-only --allow-software --tabs 3 \
            --startup-timeout 150 --duration 180 --output "$NOOKEN_WORKSPACE_QA/browser-load" >"$load_log" 2>&1 9>&- &
          load_pid=$!
          trap 'kill "$load_pid" 2>/dev/null || :; wait "$load_pid" || :' EXIT
          for ((i=0; i<300; i++)); do
            if grep -q '^BROWSER_LOAD_URL ' "$load_log"; then break; fi
            if ! kill -0 "$load_pid" 2>/dev/null; then cat "$load_log" >&2; exit 2; fi
            sleep .1
          done
          NOOKEN_PERF_BROWSER_URL=$(awk '/^BROWSER_LOAD_URL / { print $2; exit }' "$load_log")
        fi
        [[ $NOOKEN_PERF_BROWSER_URL == http://127.0.0.1:* ]] || {
          echo "The mixed desktop test needs a loopback browser workload." >&2; exit 2
        }
        export NOOKEN_PERF_BROWSER_URL
        opts+=(--script res://qa/desktop_load.gd --audio-driver Dummy)
      elif [[ $suite == --test-typing ]]; then
        case "${NOOKEN_TYPING_BROWSER:-chrome}" in
          chrome) command -v google-chrome-stable >/dev/null || { echo "Install Google Chrome for Linux before running $suite." >&2; exit 2; };;
          firefox) command -v nooken-firefox >/dev/null || { echo "Install Nooken Firefox before running $suite." >&2; exit 2; };;
          *) echo "Set NOOKEN_TYPING_BROWSER to chrome or firefox." >&2; exit 2;;
        esac
        opts+=(--script res://qa/typing_test.gd --audio-driver Dummy)
      elif [[ $suite == --test-pacing ]]; then
        export NOOKEN_PACING_FEEDBACK=1
        opts+=(--script res://qa/app_pacing.gd --audio-driver Dummy)
      elif [[ $suite == --test-system || $suite == --test-watch || $suite == --test-visor || $suite == --test-graphics ]]; then
        opts+=(--script "res://qa/${suite#--test-}_test.gd" --audio-driver Dummy)
      elif [[ $suite == --test-interapp || $suite == --test-surfaces ]]; then
        command -v google-chrome-stable >/dev/null || { echo "Install Google Chrome for Linux before running $suite." >&2; exit 2; }
        opts+=(--script "res://qa/${suite#--test-}_test.gd" --audio-driver Dummy)
      elif [[ $suite == --test-cursor ]]; then
        command -v google-chrome-stable >/dev/null || { echo "Install Google Chrome for Linux before running --test-cursor." >&2; exit 2; }
        export NOOKEN_GAME_CONFIG="$NOOKEN_WORKSPACE_QA/game.local.toml"
        opts+=(--script res://qa/pointer_test.gd --audio-driver Dummy)
      elif [[ $suite == --test-t3-crew ]]; then
        [[ -x "$HOME/.local/bin/nooken-t3" ]] || { echo "Install T3 Code for Linux first." >&2; exit 2; }
        export NOOKEN_T3_EVENTS=1
        install -m700 tests/linux/t3_status.py "$NOOKEN_WORKSPACE_QA/bin/t3_status.py"
        touch "$NOOKEN_WORKSPACE_QA/t3-crew.fixture"
        opts+=(--script res://qa/t3_crew.gd --audio-driver Dummy)
      elif [[ $suite == --test-claude ]]; then
        export HOME="$NOOKEN_WORKSPACE_QA/home" CLAUDE_CONFIG_DIR="$NOOKEN_WORKSPACE_QA/profile" NOOKEN_CLAUDE_EVENTS=1
        mkdir -p "$CLAUDE_CONFIG_DIR"
        printf '{}' > "$CLAUDE_CONFIG_DIR/settings.json"
        install -Dm700 tests/linux/claude_fixture.py "$NOOKEN_WORKSPACE_QA/bin/claude"
        export PATH="$NOOKEN_WORKSPACE_QA/bin:$PATH"
        opts+=(--script res://qa/claude_test.gd --audio-driver Dummy)
      elif [[ $suite == --test-app-drop ]]; then
        # Use the regular T3 launch path in a disposable home. No access to
        # the real agent's profile or working files is needed.
        export HOME="$NOOKEN_WORKSPACE_QA/home" XDG_CACHE_HOME="$NOOKEN_WORKSPACE_QA/cache"
        # This suite copies from a private Wayland seat into the island.
        # Keep its fixture data off the shared Windows clipboard.
        unset WSL_DISTRO_NAME
        install -Dm700 tests/linux/drag_source.py "$HOME/.local/bin/nooken-t3"
        opts+=(--script res://qa/app_drop_test.gd --audio-driver Dummy)
      elif [[ $suite == --test-files ]]; then
        opts+=(--script res://qa/file_picker_test.gd --audio-driver Dummy)
      elif [[ $suite == --test-focus ]]; then
        opts+=(--script res://qa/work_focus_test.gd --audio-driver Dummy)
      elif [[ $suite == --test-niri ]]; then
        export NOOKEN_GAME_CONFIG="$NOOKEN_WORKSPACE_QA/game.local.toml"
        opts+=(--script res://qa/niri_layout_test.gd --audio-driver Dummy)
      elif [[ $suite == --test-shortcuts ]]; then
        opts+=(--script res://qa/desktop_shortcuts.gd --audio-driver Dummy)
      elif [[ $suite == --test-apps ]]; then
        command -v google-chrome-stable >/dev/null || { echo "Install Google Chrome for Linux before running --test-apps." >&2; exit 2; }
        opts+=(--script res://qa/installed_apps.gd --audio-driver Dummy)
      elif [[ $suite == --test-launcher ]]; then
        if ! command -v google-chrome-stable >/dev/null || ! command -v mousepad >/dev/null; then
          echo "Install Google Chrome for Linux and Mousepad before running --test-launcher." >&2
          exit 2
        fi
        export XDG_CACHE_HOME="$NOOKEN_WORKSPACE_QA/cache" XDG_STATE_HOME="$NOOKEN_WORKSPACE_QA/state"
        opts+=(--script res://qa/launcher_instances.gd --audio-driver Dummy)
      else
        export NOOKEN_MCP_TEST_SCRIPT="$repo/tests/linux/mcp/test_controls.py"
        export NOOKEN_MCP_TEST_ROOT
        NOOKEN_MCP_TEST_ROOT=$(mktemp -d /tmp/nooken-ui.XXXXXXXX)
        # The suite saves this patch to switch the agent tools on and off.
        printf '[game.session]\nagent_tools_enabled = true\n' > "$NOOKEN_MCP_TEST_ROOT/agent-tools.toml"
        export NOOKEN_GAME_CONFIG="$NOOKEN_MCP_TEST_ROOT/agent-tools.toml"
        opts+=(--script res://qa/agent_controls.gd --audio-driver Dummy)
      fi
      ;;
  esac
fi
if [[ ${1:-} == --test-wayland || ${1:-} == --test-fullscreen || ${1:-} == --walk || ${1:-} == --test-link ]]; then
  mode=$1
  shift
  export NOOKEN_WAYLAND_QA
  NOOKEN_WAYLAND_QA=$(mktemp -d "$cache/wayland-check.XXXXXX")
  echo "Test directory $NOOKEN_WAYLAND_QA"
  export XDG_CONFIG_HOME="$NOOKEN_WAYLAND_QA/config"
  export XDG_DATA_HOME="$NOOKEN_WAYLAND_QA/data"
  mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
  case "$mode" in
    --test-wayland) opts+=(--script res://qa/linux_desktop.gd);;
    --test-fullscreen)
      (( !host )) || { echo "Use the native Linux player for this test." >&2; exit 2; }
      opts+=(--script res://qa/wayland_fullscreen.gd --audio-driver Dummy)
      ;;
    --test-link) (( host )) || { echo "Use --high-refresh for the link test." >&2; exit 2; }
      mkdir -m 700 "$NOOKEN_WAYLAND_QA/runtime"
      opts+=(--headless --script res://qa/host_link.gd);;
    --walk) opts+=(--script res://qa/high_refresh.gd);;
  esac
fi
user_args=(--desktop-lab)
if (( sandbox )); then user_args+=(--white-sandbox); fi
if [[ ${suite:-} == --test-profiles && ${1:-} == --computer-only ]]; then
  user_args+=("$1")
  shift
fi
if [[ ${suite:-} == --test-t3-crew && ${1:-} == --startup-only ]]; then
  user_args+=("$1")
  shift
fi
if [[ ${suite:-} == --test-gust && ${1:-} == --record-gust ]]; then
  opts+=(--fixed-fps 48)
  user_args+=("$1")
  shift
fi
if [[ ${mode:-} == --walk ]]; then
  while [[ ${1:-} == --walk-* ]]; do
    case "$1" in
      --walk-unlocked|--walk-ultra|--walk-long|--walk-exclusive) user_args+=("$1");;
      *) echo "Unknown benchmark option $1." >&2; exit 2;;
    esac
    shift
  done
fi
if [[ ${suite:-} == --test-graphics && ${1:-} == --fullscreen ]]; then
  # A tiling compositor can give a starting fullscreen window a tile first.
  # Enter fullscreen via the player after the Wayland window has mapped.
  user_args+=("--fullscreen")
  shift
fi
if [[ ${suite:-} == --test-shortcuts && ${1:-} == --work-ultra ]]; then
  user_args+=("$1")
  shift
fi
if [[ ${suite:-} == --test-hud || ${suite:-} == --test-keybindings ]]; then
  # Restart the real engine on the same disposable island. An in-memory
  # reset would not catch stale session tokens or host/Linux path changes.
  for pass in initial restore; do
    if [[ $pass == restore ]]; then user_args+=("--restore-${suite#--test-}"); fi
    if (( host )); then
      ( run_presenter "$@" ) 9>&-
    else
      "$godot" "${opts[@]}" --display-driver wayland --audio-driver Dummy "$@" -- "${user_args[@]}" 9>&-
    fi
  done
  exit 0
fi
# Only opt-in WSL players publish the Windows webcam. The helper watches
# this launcher's pidfd and must never inherit the player/build lock.
camera_config="${XDG_CONFIG_HOME:-$HOME/.config}/nooken/wsl-camera"
if (( !sandbox )) && [[ -n ${WSL_DISTRO_NAME:-} && -z ${suite:-} && -z ${mode:-} && -s "$camera_config" ]]; then
  python3 -I platform/linux/wsl/camera.py --parent "$$" --camera "$(<"$camera_config")" 9>&- </dev/null &
fi

# Parse the exit with the launch so a source edit during play cannot make
# Bash resume partway through a newer version of this file after shutdown.
if ((! host)); then
  terminal_log="$cache/terminal.log"
  if [[ ${NOOKEN_DOZEN:-} == 1 ]]; then terminal_log="$cache/wslg-renderer.log"; fi
  transcript=$(mktemp -- "$terminal_log.XXXXXXXX")
  mv -T -- "$transcript" "$terminal_log"
  export NOOKEN_TERMINAL_LOG="$terminal_log"
fi
if (( host )); then
  ( run_presenter "$@" ) 9>&-
  exit $?
elif [[ ${NOOKEN_DOZEN:-} == 1 ]]; then
  # Both D3D12 adapters report the same experimental status. Keep the raw
  # driver output on disk and summarize the known startup probes once.
  "$godot" "${opts[@]}" --display-driver wayland "$@" -- "${user_args[@]}" 9>&- 2>&1 |
    tee -- "$NOOKEN_TERMINAL_LOG" 9>&- |
    awk '
      /^Vulkan .*Using Device/ { initialized = 1 }
      !initialized && $0 == "WARNING: dzn is not a conformant Vulkan implementation, testing use only." {
        if (!reported++) {
          print "WSLg graphics: experimental Mesa Dozen (Vulkan over Direct3D 12)."
          fflush()
        }
        next
      }
      !initialized && $0 == "Dropped Escape call with ulEscapeCode : 0x03007703" { next }
      { print; fflush() }
    ' 9>&-
  exit $?
else
  (
    if (( !sandbox )) && [[ -n ${SWAYSOCK:-} && -n ${XDG_RUNTIME_DIR:-} && ${NOOKEN_DEDICATED_DESKTOP:-} == 1 ]]; then
      socket=${SWAYSOCK##*/}
      export NOOKEN_OUTPUTS_STATE="$XDG_RUNTIME_DIR/nooken-${socket%.sock}"
      "$game/bin/nooken-outputs" watch "$game/assets/art/samples/Pier.bin" 9>&- &
      background=$!
      trap 'kill "$background" 2>/dev/null || :; wait "$background" || :' EXIT
    elif (( !sandbox )) && [[ -n ${SWAYSOCK:-} && ${XDG_CURRENT_DESKTOP:-} == NookenPortable &&
           -n ${NOOKEN_PLAYER_READY:-} ]] &&
       command -v swaybg >/dev/null; then
      # Wait until the fullscreen island covers the game output before adding wallpaper.
      (
        until [[ -f $NOOKEN_PLAYER_READY ]]; do sleep .1; done
        exec swaybg -i "$game/assets/art/samples/Pier.bin" -m fill -c '#123031'
      ) 9>&- &
      background=$!
      trap 'kill "$background" 2>/dev/null || :; wait "$background" || :' EXIT
    fi
    "$godot" "${opts[@]}" --display-driver wayland "$@" -- "${user_args[@]}" 9>&- 2>&1 |
      tee -- "$NOOKEN_TERMINAL_LOG" 9>&-
  )
  exit $?
fi

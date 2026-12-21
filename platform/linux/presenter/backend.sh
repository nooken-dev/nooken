#!/usr/bin/env bash
# wsl.exe gives the link one input and two output pipes. Reserve them before
# starting Godot so logs, warnings and child process output cannot enter either.
set -euo pipefail
umask 077
session=$1
[[ $session == /* && -d $session && ! -L $session && -O $session ]] || exit 2
exec 3>&1 4>&2 5<&0
exec </dev/null >>"$session/backend.log" 2>&1
backend=$(cd "$(dirname "$0")" && pwd)
cache=$(dirname "$session")
cd "$backend/../../.."
export PUFFIN_SERVE=1 PUFFIN_PROJECT="$PWD" PUFFIN_APP_HZ="${2:-60}"
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
export PUFFIN_COMPOSITOR_LIBRARY="$cache/compositor/libpuffin_wayland.so"
case $(basename "$session") in
    workspace.*)
        export PUFFIN_WORKSPACE_QA="$session" PUFFIN_FIREFOX_PROFILE="$session/firefox"
        if [[ -f "$session/crew.fixture" ]]; then
            PUFFIN_QA_CODEX_EXE=$(type -P codex) || exit 2
            export PUFFIN_QA_CODEX_EXE
        fi
        export PUFFIN_PROJECT="$session/empty" PATH="$session/bin:$PATH"
        hash -r
        if [[ -d "$session/qa-codex" ]]; then
            [[ $(type -P codex) == "$session/bin/codex" ]] || exit 2
            export CODEX_HOME="$session/qa-codex"
        fi
        ;;
    wayland-check.*|link.*|walk.*)
        if [[ -d "$session/runtime" ]]; then export XDG_RUNTIME_DIR="$session/runtime"; fi
        export XDG_CONFIG_HOME="$session/config" XDG_DATA_HOME="$session/data" XDG_CACHE_HOME="$session/cache"
        mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME"
        ;;
    play.*) ;;
    *) exit 2 ;;
esac
exec "${PUFFIN_LINUX_GODOT:-godot}" --headless --path "$cache/island" --log-file "$session/linux-godot-$$.log" --script res://desktop/linux_backend.gd

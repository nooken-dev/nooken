#!/bin/bash -p
# Installed as the disposable launcher's "opencode" only. Keep the real
# terminal and its PTY. Never resolve another command through the test PATH.
set -euo pipefail
umask 077
base=$PUFFIN_WORKSPACE_QA
exe=$PUFFIN_QA_OPENCODE_EXE
[[ $# == 0 && -t 0 && -t 1 && $base == /*/workspace.?????? && -O $base &&
   $0 == "$base/bin/opencode" && $HOME == "$base/home" &&
   $exe == /* && -x $exe && -f $exe && ! $exe -ef $0 ]] || exit 2
cd "$base/empty"
dir="$base/offline-opencode"
# The visit test opens a second terminal. It must use a separate server
# and home, just as the first instance is isolated from the player's data.
if ! mkdir -m 700 "$dir" 2>/dev/null; then
    dir="$base/offline-opencode-2"
    mkdir -m 700 "$dir"
fi
mkdir -m 700 "$dir"/{home,config,cache,data,state,tmp,run}
# No provider settings, agent sockets, display, inherited secrets or host
# sessions. A new network namespace starts with only a down loopback device.
# PID isolation also makes helper processes die with this one-shot client.
exec /usr/bin/env -i HOME="$dir/home" PATH=/usr/bin:/bin LANG=C.UTF-8 \
    TERM="$TERM" COLORTERM=truecolor TMPDIR="$dir/tmp" XDG_RUNTIME_DIR="$dir/run" \
    XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" \
    XDG_DATA_HOME="$dir/data" XDG_STATE_HOME="$dir/state" \
    OPENCODE_DISABLE_AUTOUPDATE=1 OPENCODE_DISABLE_MODELS_FETCH=1 \
    OPENCODE_DISABLE_PROJECT_CONFIG=1 OPENCODE_TELEMETRY_DISABLED=1 \
    /usr/bin/unshare --user --map-root-user --net --pid --fork --kill-child --mount-proc \
    /usr/bin/python3 -I -B -c '
import os, socket, subprocess, sys
from pathlib import Path
if os.getpid() != 1 or os.getuid() != 0 or socket.if_nameindex() != [(1, "lo")]:
    sys.exit(2)
# The real TUI uses a local ephemeral port for its own standalone server.
subprocess.run(["/usr/sbin/ip", "link", "set", "lo", "up"], check=True)
Path(sys.argv[2]).write_text("private-net\n")
os.execv(sys.argv[1], [sys.argv[1], "--standalone"])
' "$exe" "$dir/ready"

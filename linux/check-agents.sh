#!/usr/bin/env bash
# Run only from a private, disposable terminal with --test-workspace --agents.
# Each CLI sends one short prompt. Leave the game, project and user files out.
set -euo pipefail
umask 077
dir=${PUFFIN_WORKSPACE_QA:?}
[[ ${PUFFIN_VERIFY_AGENTS:-0} == 1 && -d "$dir/empty" && -O "$dir" ]]
cd "$dir/empty"
mkdir "$dir/started" || exit 1
trap 'touch "$dir/completed"' EXIT
echo "Checking Codex and Xiaomi MiMo…"
if timeout 70 codex exec --skip-git-repo-check --ephemeral --sandbox read-only \
  -o "$dir/codex.reply" 'No tools or files. Reply with only the integer result of 123 + 684.' \
  < /dev/null > /dev/null 2>"$dir/codex.status" &&
  grep -Eq '^[[:space:]]*807[[:space:]]*$' "$dir/codex.reply"; then
    touch "$dir/codex.ok"
    echo "Codex replied correctly"
else
    echo "Codex check failed"
fi
if timeout 70 opencode run --standalone --log-level none --format json \
  -m xiaomi-token-plan-cn/mimo-v2.6-pro \
  'No tools or files. Reply with only the integer result of 413 + 322.' \
  < /dev/null >"$dir/opencode.response" 2>"$dir/opencode.status" &&
  python3 - "$dir/opencode.response" <<'PY'
import json, sys
def answer(data):
    if isinstance(data, str): return data.strip() == '735'
    if isinstance(data, dict): return any(answer(v) for v in data.values())
    if isinstance(data, list): return any(map(answer, data))
    return False
sys.exit(not any(answer(json.loads(line)) for line in open(sys.argv[1]) if line.startswith('{')))
PY
then
    touch "$dir/opencode.ok"
    echo "OpenCode on Xiaomi MiMo replied correctly"
else
    echo "OpenCode check failed"
fi

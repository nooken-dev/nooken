#!/usr/bin/env bash
# Install one tutorial agent, or the standard developer desk tools with no arguments.
set -euo pipefail
source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
exec /usr/bin/python3 -I -B "$source_dir/agents/agent_install.py" "$@"

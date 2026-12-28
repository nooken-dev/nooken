#!/usr/bin/env bash
set -euo pipefail

git lfs install --local
git lfs pull --include="$1"

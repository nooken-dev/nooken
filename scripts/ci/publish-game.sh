#!/usr/bin/env bash
set -euo pipefail

tag=${GITHUB_REF_NAME:?}
if [[ ! $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$ ]]; then
  echo "Expected a game version tag such as v1.2.3 or v1.2.3-beta.1." >&2
  exit 1
fi

# Resolve annotated and lightweight tags to commits and check for changes during the build.
tag_commit=$(gh api "repos/$GITHUB_REPOSITORY/commits/refs/tags/$tag" --jq .sha)
if [[ $tag_commit != "$(git rev-parse HEAD)" ]]; then
  echo "The remote tag $tag no longer points to the built commit." >&2
  exit 1
fi

options=(--repo "$GITHUB_REPOSITORY" --verify-tag --title "Nooken $tag" --notes-from-tag)
if [[ $tag == *-* ]]; then
  options+=(--prerelease)
fi

gh release create "$tag" dist/LICENSE dist/nooken-linux-x86_64.zip dist/nooken-source.zip "${options[@]}"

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

# A shallow Actions checkout can store the tag ref as the commit, without its annotation.
annotation=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/tags/$tag" --jq 'select(.object.type == "tag") | .object.sha')
if [[ -n $annotation ]]; then
  notes=$(gh api "repos/$GITHUB_REPOSITORY/git/tags/$annotation" --jq .message)
else
  notes=$(git log -1 --format=%B HEAD)
fi

options=(--repo "$GITHUB_REPOSITORY" --verify-tag --title "Nooken $tag" --notes-file -)
if [[ $tag == *-* ]]; then
  options+=(--prerelease)
fi

player_checksum=$(sha256sum dist/nooken-linux-x86_64.zip)
source_checksum=$(sha256sum dist/nooken-source.zip)
cat > dist/nooken-install.json <<JSON
{
  "tag": "$tag",
  "revision": "$tag_commit",
  "sha256": {
    "nooken-linux-x86_64.zip": "${player_checksum%% *}",
    "nooken-source.zip": "${source_checksum%% *}"
  }
}
JSON

printf '%s\n' "$notes" | gh release create "$tag" dist/LICENSE dist/nooken-linux-x86_64.zip \
  dist/nooken-source.zip dist/nooken-install.json "${options[@]}"

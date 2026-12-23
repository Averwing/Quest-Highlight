#!/bin/bash
# Prints the CHANGELOG.md notes for one version only, e.g. release-notes.sh 1.0.4
# Leaves out the version heading and the "Release name" line, which CurseForge shows itself.
set -euo pipefail
notes=$(tr -d '\r' < CHANGELOG.md | awk -v want="## v$1" '
  /^## / { on = ($0 == want); next }
  on && !/^\*\*Release name:\*\*/ { print }' | sed '/./,$!d')
if [ -z "$notes" ]; then echo "::error::CHANGELOG.md has no notes for v$1" >&2; exit 1; fi
printf '%s\n' "$notes"

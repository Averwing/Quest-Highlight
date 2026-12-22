#!/bin/bash
# Used by workflows/new-version.yml. BEFORE is the commit main pointed at before this push.
set -euo pipefail
version_of() { sed -n 's/^## Version: *//p' | tr -d '\r'; }

new=$(version_of < QuestHighlight.toc)
old=$(git show "$BEFORE:QuestHighlight.toc" | version_of)
if [ "$new" = "$old" ]; then echo "Version is still $old. Nothing to release."; exit 0; fi

if ! [[ $new =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then echo "::error::\"$new\" is not a version like 1.0.4"; exit 1; fi
if [ "$(printf '%s\n' "$old" "$new" | sort -V | tail -1)" != "$new" ]; then
  echo "::error::Version went down from $old to $new"; exit 1
fi
if ! grep -q "^## v$new\s*$" CHANGELOG.md; then echo "::error::CHANGELOG.md has no entry for v$new"; exit 1; fi
if [ -z "${CF_API_KEY:-}" ]; then echo "::error::The CF_API_KEY secret is missing"; exit 1; fi

# On a re-run the tag may already be there; it must point at this same commit.
if git rev-parse -q --verify "refs/tags/v$new" >/dev/null; then
  if [ "$(git rev-parse "v$new^{commit}")" != "$(git rev-parse HEAD)" ]; then
    echo "::error::v$new was already released from another commit"; exit 1
  fi
else
  git tag "v$new"
  git push origin "refs/tags/v$new"
fi
gh workflow run release.yml --ref "v$new"
echo "Releasing v$new"

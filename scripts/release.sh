#!/bin/sh
set -e

# Bumps the latest v* tag and pushes it. GitHub Actions picks it up and
# builds + notarizes + publishes the .dmg to a new GitHub release.
#
# usage: ./scripts/release.sh [patch|minor|major]   (default: patch)

BUMP="${1:-patch}"

case "$BUMP" in
  patch|minor|major) ;;
  *)
    echo "error: bump must be one of: patch, minor, major (got '$BUMP')" >&2
    exit 1
    ;;
esac

LATEST=$(git tag -l 'v*' --sort=-v:refname | head -1)

if [ -z "$LATEST" ]; then
  MAJOR=0
  MINOR=0
  PATCH=0
else
  VERSION="${LATEST#v}"
  MAJOR="${VERSION%%.*}"
  REST="${VERSION#*.}"
  MINOR="${REST%%.*}"
  PATCH="${REST#*.}"
fi

case "$BUMP" in
  major) NEXT="v$((MAJOR + 1)).0.0" ;;
  minor) NEXT="v${MAJOR}.$((MINOR + 1)).0" ;;
  patch) NEXT="v${MAJOR}.${MINOR}.$((PATCH + 1))" ;;
esac

echo "$LATEST -> $NEXT ($BUMP)"

# The release body is this version's CHANGELOG.md section, read from the
# commit being tagged, so an uncommitted edit doesn't count.
if ! git show HEAD:CHANGELOG.md | "$(dirname "$0")/changelog-section.sh" "$NEXT" - >/dev/null; then
  echo "Add a \"## ${NEXT#v} — $(date +%Y-%m-%d)\" section to CHANGELOG.md (move the Unreleased notes under it)," >&2
  echo "commit and push it, then run this again." >&2
  exit 1
fi

# The website's demo video shows the Small HUD, the review card and the
# paste, which are drawn from UI/ and the design system. Watching the folders
# rather than a list of files means a new HUD file can't be missed; the price
# is the odd reminder for a change the video doesn't show. A reminder only:
# the release goes ahead either way.
if [ -n "$LATEST" ]; then
  DEMO_FILES=$(git diff --name-only "$LATEST" HEAD -- \
    VoiceToText/VoiceToText/UI \
    VoiceToText/VoiceToText/DesignSystem)
  if [ -n "$DEMO_FILES" ]; then
    echo "note: the HUD and design-system files changed since $LATEST:" >&2
    echo "$DEMO_FILES" | sed 's/^/  /' >&2
    echo "  Re-shoot the website demo once this is released: see website/DEMO-TAKE.md." >&2
  fi
fi

git tag "$NEXT"
git push origin "$NEXT"
echo "Released $NEXT"

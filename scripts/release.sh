#!/bin/sh
set -e

# Bumps the latest v* tag and pushes it. GitHub Actions picks it up and
# builds + notarizes + publishes the .dmg to a new GitHub release.
#
# The release notes come from CHANGELOG.md. What is under "## Unreleased"
# becomes the new version's section, committed to main and pushed with the tag.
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

cd "$(dirname "$0")/.."

stop() {
  echo "error: $1" >&2
  exit 1
}

# Release what is on GitHub's main, not whatever this folder last pulled.
[ "$(git branch --show-current)" = main ] || stop "releases are made from main; switch to it first"
git fetch --quiet --tags origin main
git merge --quiet --ff-only origin/main || stop "couldn't bring main up to date with GitHub (see above)"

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
# commit being tagged. It is already there when an earlier try got as far as
# the commit, or when it was written by hand.
VERSION="${NEXT#v}"
HEADING="## $VERSION — $(date +%Y-%m-%d)"
if ! git show HEAD:CHANGELOG.md | scripts/changelog-section.sh "$VERSION" - >/dev/null 2>&1; then
  git diff --quiet HEAD -- CHANGELOG.md || stop "CHANGELOG.md has uncommitted changes; commit or undo them first"
  scripts/changelog-section.sh Unreleased >/dev/null 2>&1 \
    || stop "nothing to release: write what changed under \"## Unreleased\" in CHANGELOG.md, then commit it"
  awk -v heading="$HEADING" '
    { print }
    !done && /^## Unreleased[ \t]*$/ { print ""; print heading; done = 1 }
  ' CHANGELOG.md > CHANGELOG.md.new
  mv CHANGELOG.md.new CHANGELOG.md
  # Only the changelog, whatever else is changed or staged here.
  if ! git commit --quiet -m "docs(changelog): mark $VERSION as released" -- CHANGELOG.md; then
    git checkout --quiet HEAD -- CHANGELOG.md
    stop "couldn't commit the release notes, so nothing was released"
  fi
fi
echo "Release notes for $NEXT:"
git show HEAD:CHANGELOG.md | scripts/changelog-section.sh "$VERSION" -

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

# Both or neither. Without the tag gone, the next try would skip a version.
git tag "$NEXT"
if ! git push --atomic origin main "$NEXT"; then
  git tag -d "$NEXT" >/dev/null
  stop "couldn't push $NEXT, so nothing was released; run this again"
fi
echo "Tagged $NEXT. GitHub is building it now, and it is out once it shows on the releases page."

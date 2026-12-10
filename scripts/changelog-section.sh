#!/bin/sh
set -eu

# Prints one version's notes from CHANGELOG.md: the lines under its
# "## <version> — <date>" heading, up to the next "## " heading, without HTML
# comments or the blank lines around them. The release workflow uses this as
# the GitHub release body, and scripts/release.sh checks it before tagging.
#
# Exits 1, saying why on stderr, when the version has no section or the
# section has nothing in it.
#
# usage: scripts/changelog-section.sh <version> [changelog]
#   version    0.3.20 or v0.3.20
#   changelog  path to the file (default: CHANGELOG.md beside scripts/);
#              "-" reads it from stdin

VERSION="${1:?usage: changelog-section.sh <version> [changelog]}"
VERSION="${VERSION#v}"
CHANGELOG="${2:-$(dirname "$0")/../CHANGELOG.md}"

if [ "$CHANGELOG" != "-" ] && [ ! -f "$CHANGELOG" ]; then
  echo "error: no changelog at $CHANGELOG" >&2
  exit 1
fi

# awk reads "-" as stdin.
NOTES=$(awk -v version="$VERSION" '
  # The version a "## " heading names: its first word, without a leading
  # "v" or "[" (as in "## [0.3.20] — …"), cut at a space or "]".
  function heading_version(line) {
    sub(/^##[ \t]+/, "", line)
    sub(/^\[/, "", line)
    sub(/^[vV]/, "", line)
    match(line, /^[^ \t\]]+/)
    return substr(line, RSTART, RLENGTH)
  }

  /^##[ \t]/ {
    if (inside) exit
    if (heading_version($0) == version) { inside = 1; found = 1 }
    next
  }

  !inside { next }

  # HTML comments, single- or multi-line, are notes to whoever edits the
  # file. A line that held only a comment goes, rather than leave a blank.
  {
    line = $0
    had_comment = in_comment
    if (in_comment) {
      if (index(line, "-->") == 0) next
      line = substr(line, index(line, "-->") + 3)
      in_comment = 0
    }
    while (index(line, "<!--") > 0) {
      had_comment = 1
      start = index(line, "<!--")
      rest = substr(line, start + 4)
      if (index(rest, "-->") == 0) { line = substr(line, 1, start - 1); in_comment = 1; break }
      line = substr(line, 1, start - 1) substr(rest, index(rest, "-->") + 3)
    }
    if (had_comment && line !~ /[^ \t]/) next
    lines[++count] = line
    if (line ~ /[^ \t]/) { if (!first) first = count; last = count }
  }

  END {
    if (!found) exit 2
    if (!first) exit 3
    for (i = first; i <= last; i++) print lines[i]
  }
' "$CHANGELOG") || STATUS=$?

case "${STATUS:-0}" in
  0) printf '%s\n' "$NOTES" ;;
  2) echo "error: CHANGELOG.md has no \"## $VERSION\" section" >&2; exit 1 ;;
  3) echo "error: the \"## $VERSION\" section of CHANGELOG.md is empty" >&2; exit 1 ;;
  *) echo "error: couldn't read the changelog (awk exited ${STATUS})" >&2; exit 1 ;;
esac

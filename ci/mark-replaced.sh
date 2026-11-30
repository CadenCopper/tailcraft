#!/usr/bin/env bash
# Adds "Replaced by <new-tag>" to the top of the newest published release before it.
# Leaves it alone when it already says so or was withdrawn, so a re-run changes nothing.
# Usage: ci/mark-replaced.sh <owner/repo> <new-tag>
set -euo pipefail
[ $# -eq 2 ] || { echo "usage: $0 <owner/repo> <new-tag>" >&2; exit 2; }
repo=$1 new=$2

prev=$(gh release list --repo "$repo" --limit 50 --json tagName,isDraft |
  jq -r --arg new "$new" '[.[] | select(.isDraft | not) | select(.tagName != $new)][0].tagName // empty')
[ -n "$prev" ] || { echo "no earlier release to mark"; exit 0; }

body=$(gh release view "$prev" --repo "$repo" --json body --jq .body)
case $body in
  '> Replaced by'* | '> **Withdrawn'*) echo "$prev is already marked"; exit 0 ;;
esac
url=$(gh release view "$new" --repo "$repo" --json url --jq .url)
f=$(mktemp)
trap 'rm -f "$f"' EXIT
printf '> Replaced by [%s](%s). Please update.\n\n%s\n' "$new" "$url" "$body" > "$f"
gh release edit "$prev" --repo "$repo" --notes-file "$f"
echo "marked $prev as replaced by $new"

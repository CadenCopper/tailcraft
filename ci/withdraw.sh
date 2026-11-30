#!/usr/bin/env bash
# Withdraws a release with a security problem:
#   - deletes its jar, so nobody installs it;
#   - swaps its join.ps1 and join.sh for <replaced-by>'s, so old invites install the fixed friend
#     setup and -Uninstall/--uninstall keep working (the scripts work with any server address);
#   - rewrites its SHA256SUMS for the files left;
#   - puts "Withdrawn: <reason>. Use <replaced-by> instead." at the top of its notes.
# Every check, and every download it needs, runs before the first change. A second run changes
# nothing more; a run with a newer <replaced-by> points the notes at it instead.
# Usage: ci/withdraw.sh <owner/repo> <version> <replaced-by> <reason>
set -euo pipefail
[ $# -eq 4 ] || { echo "usage: $0 <owner/repo> <version> <replaced-by> <reason>" >&2; exit 2; }
repo=$1 version=$2 fixed=$3 reason=$4
die() { echo "withdraw: $1" >&2; exit 1; }

for t in "$version" "$fixed"; do
  [[ $t =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "'$t' is not a version tag like v1.2.3"
done
[ "$version" != "$fixed" ] || die "a release can't replace itself"
[ "$(printf '%s\n%s\n' "$version" "$fixed" | sort -V | tail -n 1)" = "$fixed" ] || die "$fixed is older than $version"
[[ $reason != *$'\n'* && $reason != *$'\r'* ]] || die "the reason must be one line"
[[ $reason != *'<'* ]] || die "the reason can't contain < (it would be read as HTML in the notes)"
reason=${reason%.}
[ -n "$reason" ] && [ ${#reason} -le 200 ] || die "the reason must be 1 to 200 characters"

view() { gh release view "$1" --repo "$repo" --json "$2" --jq ".$2"; }
view "$version" body >/dev/null || die "release $version not found"
[ "$(view "$fixed" isDraft 2>/dev/null || echo missing)" = false ] || die "$fixed is not a published release"
case $(view "$fixed" body) in '> **Withdrawn'*) die "$fixed is withdrawn itself" ;; esac

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/fixed" "$work/old"

gh release download "$fixed" --repo "$repo" -D "$work/fixed" -p join.ps1 -p join.sh ||
  die "could not download join.ps1 and join.sh from $fixed"
[ -s "$work/fixed/join.ps1" ] && [ -s "$work/fixed/join.sh" ] || die "$fixed has no join.ps1 or join.sh"
gh release download "$version" --repo "$repo" -D "$work/old" || die "could not download the files of $version"
fixed_url=$(view "$fixed" url)
body=$(view "$version" body)

# Changes start here
jar="TailCraft-${version#v}.jar"
if [ -e "$work/old/$jar" ]; then
  gh release delete-asset "$version" "$jar" --repo "$repo" --yes
  rm "$work/old/$jar"
  echo "deleted $jar from $version"
else
  echo "$version has no $jar (already deleted?)"
fi

# --clobber replaces each file in place; if it fails part way, run the workflow again
if ! cmp -s "$work/fixed/join.ps1" "$work/old/join.ps1" || ! cmp -s "$work/fixed/join.sh" "$work/old/join.sh"; then
  gh release upload "$version" "$work/fixed/join.ps1" "$work/fixed/join.sh" --repo "$repo" --clobber
  echo "replaced join.ps1 and join.sh in $version with $fixed's"
fi
cp "$work/fixed/join.ps1" "$work/fixed/join.sh" "$work/old/"

rm -f "$work/old/SHA256SUMS"
if command -v sha256sum >/dev/null; then sum=(sha256sum); else sum=(shasum -a 256); fi
(cd "$work/old" && "${sum[@]}" -- *) > "$work/SHA256SUMS"
current=$(mktemp -d "$work/cur.XXXX")
gh release download "$version" --repo "$repo" -D "$current" -p SHA256SUMS || true
if ! cmp -s "$work/SHA256SUMS" "$current/SHA256SUMS"; then
  gh release upload "$version" "$work/SHA256SUMS" --repo "$repo" --clobber
  echo "rewrote SHA256SUMS in $version"
fi

line="> **Withdrawn:** $reason. Use [$fixed]($fixed_url) instead."
case $body in
  "$line"*) echo "$version's notes already say it is withdrawn in favour of $fixed" ;;
  *)
    # An earlier withdraw pointed at an older fix: replace its line (and the blank line after it)
    case $body in '> **Withdrawn'*) body=$(printf '%s\n' "$body" | sed '1d' | sed '1{/^$/d;}') ;; esac
    printf '%s\n\n%s\n' "$line" "$body" > "$work/notes.md"
    gh release edit "$version" --repo "$repo" --notes-file "$work/notes.md"
    echo "marked $version as withdrawn in its notes, pointing at $fixed" ;;
esac

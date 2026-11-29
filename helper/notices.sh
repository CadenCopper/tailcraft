#!/usr/bin/env bash
# Write the license (and NOTICE, for Apache-2.0) of every Go module linked into the helper.
#   notices.sh <helper-binary> <output-file>
# Fails if a module has no license file, so a new dependency can't ship unattributed.
set -euo pipefail
bin=${1:?binary}; out=${2:?output}
cache=$(go env GOMODCACHE)
{
  echo "TailCraft bundles a helper program built from the Go modules below."
  echo "Each module's license follows. TailCraft itself is MIT-licensed (see LICENSE)."
  go version -m "$bin" | awk '$1=="dep"{print $2, $3}' | while read -r mod ver; do
    # The module cache escapes upper-case letters as !lower.
    dir="$cache/$(printf '%s' "$mod" | perl -pe 's/([A-Z])/!\l$1/g')@$ver"
    lic=$(ls "$dir" 2>/dev/null | grep -iE '^(LICENSE|LICENCE|COPYING)(\.md|\.txt)?$' | head -1) ||
      { echo "notices.sh: no license file for $mod@$ver" >&2; exit 1; }
    printf '\n\n==== %s %s ====\n\n' "$mod" "$ver"
    cat "$dir/$lic"
    for n in NOTICE NOTICE.txt NOTICE.md; do
      if [ -f "$dir/$n" ]; then printf '\n---- NOTICE ----\n\n'; cat "$dir/$n"; fi
    done
  done
} > "$out"

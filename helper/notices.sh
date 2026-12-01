#!/usr/bin/env bash
# Write the licenses of everything linked into a Go binary we ship (the helper, the macOS tailcat):
# Go's own (standard library and runtime), then each module's license and NOTICE, if it has one.
#   notices.sh <go-binary> <output-file>
# Fails if a module has no license file, so a new dependency can't ship unattributed.
set -euo pipefail
bin=${1:?binary}; out=${2:?output}
cache=$(go env GOMODCACHE)
goroot=$(go env GOROOT)
# Homebrew keeps Go's LICENSE beside GOROOT (…/go/<version>/LICENSE, GOROOT …/libexec)
for golic in "$goroot/LICENSE" "$goroot/../LICENSE" ""; do [ -f "$golic" ] && break; done
[ -n "$golic" ] || { echo "notices.sh: no Go LICENSE in or beside $goroot" >&2; exit 1; }
{
  echo "This program is built with Go and the Go modules below. Each license follows."
  echo "TailCraft itself is MIT-licensed (see LICENSE)."
  printf '\n\n==== Go standard library and runtime %s ====\n\n' "$(go version -m "$bin" | awk 'NR==1{print $NF}')"
  cat "$golic"
  # The main module too, unless it is built from this repo: a tailcat build's main module is tailcat.
  go version -m "$bin" | awk '$1=="dep" || ($1=="mod" && $3!="(devel)") {print $2, $3}' | while read -r mod ver; do
    # The module cache escapes upper-case letters as !lower.
    dir="$cache/$(printf '%s' "$mod" | perl -pe 's/([A-Z])/!\l$1/g')@$ver"
    lic=
    for f in "$dir"/*; do
      case $(printf '%s' "${f##*/}" | tr '[:upper:]' '[:lower:]') in
        license | license.md | license.txt | licence | licence.md | licence.txt | copying | copying.md | copying.txt)
          lic=${f##*/}; break ;;
      esac
    done
    [ -n "$lic" ] || { echo "notices.sh: no license file for $mod@$ver" >&2; exit 1; }
    printf '\n\n==== %s %s ====\n\n' "$mod" "$ver"
    cat "$dir/$lic"
    for n in NOTICE NOTICE.txt NOTICE.md; do
      if [ -f "$dir/$n" ]; then printf '\n---- NOTICE ----\n\n'; cat "$dir/$n"; fi
    done
  done
} > "$out"

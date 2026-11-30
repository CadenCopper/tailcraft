#!/usr/bin/env bash
# Prints a release body: [body-file] with any old "## Tested on" section dropped, then a new one
# built from the boot matrix in <ci.yml>, which the release CI has just passed.
# Usage: ci/release-notes.sh <ci.yml> [body-file]
set -euo pipefail
[ $# -ge 1 ] && [ $# -le 2 ] || { echo "usage: $0 <ci.yml> [body-file]" >&2; exit 2; }
ci=$1 body=${2:-/dev/null}

rows=$(sed -n -E 's/.*\{ *os: *ubuntu-latest, *paper: *"([^"]+)", *java: *([0-9]+),.*/\1 \2/p' "$ci" |
  while read -r paper java; do
    [ "$paper" = latest ] && paper="the newest stable Paper at release time" || paper="Paper $paper"
    echo "| $paper | Java $java |"
  done)
[ -n "$rows" ] || { echo "no boot entries for ubuntu-latest found in $ci" >&2; exit 1; }

# Everything before an old "## Tested on" heading, without trailing blank lines
awk '/^## Tested on/ { exit } { print }' "$body" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}'
[ -s "$body" ] && echo

echo "## Tested on"
echo
echo "CI started a real Paper server with this release and ran every \`/tailcraft\` command on:"
echo
echo "| Paper | Java |"
echo "|---|---|"
echo "$rows"
echo
server="- **Server:** Linux x86_64 (started with every Paper version above) and Linux ARM64 (built, not started in CI)."
if grep -q -E 'os: *macos-latest.*--expect-unsupported' "$ci"; then
  server="$server Other systems load the plugin but don't start the helper; checked on macOS."
fi
echo "$server"
echo "- **Friend setup:** Windows PowerShell 5.1 and 7, Linux and macOS."
echo "- **Scanned:** govulncheck found no known vulnerability in code that the server helpers or the macOS tailcat call; gitleaks found no secrets in the source."
echo "- **Checksums:** \`SHA256SUMS\`. Releases made after the repository went public also carry a GitHub build attestation; see [SECURITY.md](https://github.com/CadenCopper/tailcraft/blob/main/SECURITY.md#checking-a-download)."

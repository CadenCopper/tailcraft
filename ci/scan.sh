#!/usr/bin/env bash
# Security scans; exits non-zero on any finding.
#   ci/scan.sh source            gitleaks on the tree, govulncheck on the helper's Go source
#   ci/scan.sh binaries <file>…  govulncheck on built Go binaries (helpers, macOS tailcat)
# Tools are pinned here. A gitleaks already on PATH is used as is (local dev); otherwise the
# pinned Linux x86_64 release is downloaded and its checksum checked.
set -euo pipefail
GOVULNCHECK_VERSION=v1.10.0
GITLEAKS_VERSION=8.30.1
GITLEAKS_SHA256=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb # linux_x64 tarball

root=$(cd "$(dirname "$0")/.." && pwd)
bin=${RUNNER_TEMP:-${TMPDIR:-/tmp}}/tailcraft-scan-bin
mkdir -p "$bin"

govulncheck() {
  [ -x "$bin/govulncheck" ] || GOBIN=$bin go install "golang.org/x/vuln/cmd/govulncheck@$GOVULNCHECK_VERSION"
  "$bin/govulncheck" "$@"
}

gitleaks() {
  if type -P gitleaks >/dev/null; then command gitleaks "$@"; return; fi # a real file, not this function
  if [ ! -x "$bin/gitleaks" ]; then
    [ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || { echo "install gitleaks first (brew install gitleaks)" >&2; exit 1; }
    tgz=$bin/gitleaks.tar.gz
    curl -fsSL --retry 3 -o "$tgz" \
      "https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS_VERSION/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"
    echo "$GITLEAKS_SHA256  $tgz" | sha256sum -c --quiet
    tar -xzf "$tgz" -C "$bin" gitleaks
  fi
  "$bin/gitleaks" "$@"
}

case ${1:-} in
  source)
    [ $# -eq 1 ] || { echo "usage: $0 source" >&2; exit 2; }
    (cd "$root" && gitleaks dir . --no-banner --redact)
    (cd "$root/helper" && govulncheck ./...) ;;
  binaries)
    shift
    [ $# -ge 1 ] || { echo "usage: $0 binaries <file>..." >&2; exit 2; }
    for f in "$@"; do
      [ -f "$f" ] || { echo "no such binary: $f" >&2; exit 1; }
      echo "govulncheck $f"
      govulncheck -mode=binary "$f"
    done ;;
  *) echo "usage: $0 source | binaries <file>..." >&2; exit 2 ;;
esac

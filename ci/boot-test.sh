#!/usr/bin/env bash
# Boots a real Paper server with the plugin jar.
# Usage: ci/boot-test.sh [--expect-unsupported] <paper-version> <jar>
# Normal mode passes on "Helper ready"; --expect-unsupported (macOS) passes when the helper is
# refused cleanly: unsupported-platform log, plugin still enabled, `tailcraft status` says so.
set -euo pipefail

expect_unsupported=0
if [ "${1:-}" = "--expect-unsupported" ]; then expect_unsupported=1; shift; fi
[ $# -eq 2 ] || { echo "usage: $0 [--expect-unsupported] <paper-version> <jar>" >&2; exit 2; }
version=$1
jar=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")

dir=$(mktemp -d)
log=$dir/server.log
pid=
cleanup() {
  [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
  exec 3>&- || true
  rm -rf "$dir"
}
trap cleanup EXIT
fail() {
  echo "BOOT TEST FAILED: $1" >&2
  tail -n 200 "$log" >&2 2>/dev/null || true
  exit 1
}

meta=$(curl -fsSL --retry 3 --max-time 120 "https://fill.papermc.io/v3/projects/paper/versions/$version/builds/latest") ||
  fail "could not fetch Paper build info for $version"
read -r url sha < <(printf '%s' "$meta" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)["downloads"]["server:default"]
    print(d["url"], d["checksums"]["sha256"])
except (ValueError, KeyError, TypeError):
    sys.exit(1)') || fail "Paper build info for $version has no downloads.\"server:default\" url/sha256"
case $url in https://*) ;; *) fail "Paper download url is not https: $url" ;; esac
cd "$dir"
curl -fsSL --retry 3 --max-time 120 -o paper.jar "$url" || fail "Paper download failed"
[ -s paper.jar ] || fail "downloaded Paper jar is empty"
if command -v sha256sum >/dev/null; then got=$(sha256sum paper.jar | cut -d' ' -f1); else got=$(shasum -a 256 paper.jar | cut -d' ' -f1); fi
[ "$got" = "$sha" ] || fail "Paper jar sha256 mismatch (got $got, want $sha)"
echo 'eula=true' >eula.txt
printf 'online-mode=true\nserver-port=25565\nlevel-type=minecraft:flat\n' >server.properties
mkdir plugins
cp "$jar" plugins/TailCraft.jar

mkfifo in
java -Xmx1G -jar paper.jar --nogui <in >"$log" 2>&1 &
pid=$!
exec 3>in # keep the console open for the whole run

# wait_for <pattern> <seconds>: 0 found, 1 timed out, 2 server exited
# need <pattern> <seconds> <what>: wait_for or fail with the right reason
need() {
  local rc=0
  wait_for "$1" "$2" || rc=$?
  [ "$rc" = 0 ] || fail "$3 ($([ "$rc" = 2 ] && echo 'server exited early' || echo "timed out after $2 s"))"
}
wait_for() {
  local i=0
  while [ "$i" -lt "$2" ]; do
    grep -q -- "$1" "$log" && return 0
    kill -0 "$pid" 2>/dev/null || return 2
    sleep 1
    i=$((i + 1))
  done
  return 1
}

if [ "$expect_unsupported" = 1 ]; then
  need 'does not support this platform' 180 "no unsupported-platform message"
  echo 'tailcraft status' >&3
  need 'not supported on this platform' 30 "status did not report the unsupported platform"
  ! grep -q 'Helper ready at address' "$log" || fail "helper started on an unsupported platform"
else
  need '\[TailCraft\] Helper ready at address' 180 "helper never became ready"
fi

echo stop >&3
for _ in $(seq 60); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
if kill -0 "$pid" 2>/dev/null; then kill "$pid"; sleep 3; kill -9 "$pid" 2>/dev/null || true; fail "server did not stop within 60 s"; fi
pid=
if grep -q -e "Could not load 'plugins/TailCraft.jar'" -e 'Error occurred while enabling TailCraft' "$log"; then
  fail "plugin failed to load or enable"
fi
echo "boot test ok (paper $version$([ "$expect_unsupported" = 1 ] && echo ", expect-unsupported"))"

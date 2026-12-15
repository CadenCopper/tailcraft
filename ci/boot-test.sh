#!/usr/bin/env bash
# Boots a real Paper server with the plugin jar.
# Usage: ci/boot-test.sh [--expect-unsupported] <paper-version|latest> <jar>
# "latest" is the newest stable Paper release, so a new Paper version gets tested before anyone reports it.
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

if [ "$version" = latest ]; then
  version=$(curl -fsSL --retry 3 --max-time 60 https://fill.papermc.io/v3/projects/paper | python3 -c '
import json, re, sys
for group in json.load(sys.stdin)["versions"].values():
    for v in group:
        if re.fullmatch(r"[0-9.]+", v):
            print(v); sys.exit(0)
sys.exit(1)') || fail "could not find the latest stable Paper version"
  echo "latest stable Paper is $version"
fi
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

# wait_for <pattern> <seconds> [count]: 0 found (count lines, default 1), 1 timed out, 2 server exited
# need <pattern> <seconds> <what>: wait_for or fail with the right reason
need() {
  local rc=0
  wait_for "$1" "$2" || rc=$?
  [ "$rc" = 0 ] || fail "$3 ($([ "$rc" = 2 ] && echo 'server exited early' || echo "timed out after $2 s"))"
}
wait_for() {
  local i=0
  while [ "$i" -lt "$2" ]; do
    [ "$(grep -c -- "$1" "$log")" -ge "${3:-1}" ] && return 0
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
  echo 'tailcraft invite' >&3
  need 'has no address yet' 30 "invite did not explain the missing address"
else
  need '\[TailCraft\] Helper ready at address' 180 "helper never became ready"
  echo 'tailcraft status' >&3
  need 'Helper:.*up for' 30 "status did not report the helper as up"
  echo 'tailcraft invite' >&3
  need 'Join-TailCraft -Address' 30 "invite did not print the Windows line"
  need 'bash -s --' 30 "invite did not print the Linux and macOS line"
  # Notch is a public Mojang account; the lookup needs the internet, like a real add does.
  # Mojang's API sometimes blocks CI runners, so a failed lookup gets two more tries.
  answer='Added Notch\|account named Notch\|lookup for Notch timed out'
  for try in 1 2 3; do
    echo "tailcraft add Notch nodekey:$(printf 'ab%.0s' $(seq 32))" >&3
    rc=0
    wait_for "$answer" 60 "$try" || rc=$?
    [ "$rc" = 0 ] || fail "add did not finish ($([ "$rc" = 2 ] && echo 'server exited early' || echo 'timed out after 60 s'))"
    grep -q 'Added Notch' "$log" && break
    [ "$try" = 3 ] && fail "add could not look up Notch in 3 tries (Mojang's lookup may be blocking this runner)"
    echo "Notch lookup failed (try $try of 3), retrying in 20 s"
    sleep 20
  done
  echo 'tailcraft list' >&3
  need 'Notch.*invited' 30 "list did not show the added friend"
  echo 'tailcraft remove Notch' >&3
  need 'Removed Notch' 30 "remove did not finish"
fi
# The other commands, so a Paper API change that breaks one shows up here
echo 'tailcraft help' >&3
need 'TailCraft commands' 30 "help did not answer"
echo 'tailcraft list' >&3
need 'No friends yet' 30 "list did not answer"
echo 'tailcraft reload' >&3
need 'Reloaded' 30 "reload did not answer"
# Command errors are caught by Paper and only logged, so look for them
if grep -E -e 'Unhandled exception executing command' -e 'generated an exception while executing task' \
  -e 'NoSuchMethodError' -e 'NoSuchFieldError' -e 'NoClassDefFoundError' -e 'AbstractMethodError' "$log"; then
  fail "an error was logged while running the commands"
fi

echo stop >&3
for _ in $(seq 60); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
if kill -0 "$pid" 2>/dev/null; then kill "$pid"; sleep 3; kill -9 "$pid" 2>/dev/null || true; fail "server did not stop within 60 s"; fi
pid=
if grep -q -e "Could not load 'plugins/TailCraft.jar'" -e 'Error occurred while enabling TailCraft' "$log"; then
  fail "plugin failed to load or enable"
fi
echo "boot test ok (paper $version$([ "$expect_unsupported" = 1 ] && echo ", expect-unsupported"))"

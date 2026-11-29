#!/usr/bin/env bash
# Build TailCraft and install it on a Paper server over SSH. Run on the build machine.
#   deploy/install-server.sh [--release vX.Y.Z] <ssh-host> <server-dir> [systemd-service]
# With --release the jar comes from that GitHub release (checked against SHA256SUMS) instead of a local build.
# <server-dir> is the folder that holds the Paper jar and plugins/. With a service name the
# server is restarted and the script waits for the helper; without one, restart it yourself.
set -euo pipefail
usage="usage: install-server.sh [--release vX.Y.Z] <ssh-host> <server-dir> [systemd-service]"
release=; pos=()
while [ $# -gt 0 ]; do
  case $1 in
    --release) [ $# -ge 2 ] && [ -n "$2" ] && [ -z "$release" ] || { echo "$usage" >&2; exit 1; }; release=$2; shift 2 ;;
    -*) echo "$usage" >&2; exit 1 ;;
    *) pos+=("$1"); shift ;;
  esac
done
[ ${#pos[@]} -ge 2 ] && [ ${#pos[@]} -le 3 ] || { echo "$usage" >&2; exit 1; }
if [ -n "$release" ]; then
  [[ $release =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || { echo "Bad release '$release'; expected vX.Y.Z." >&2; exit 1; }
fi
host=${pos[0]}; dir=${pos[1]}; svc=${pos[2]:-}

# 1. With --release, fetch and verify the jar first; nothing touches the server until that succeeds.
if [ -n "$release" ]; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  command -v shasum >/dev/null || { echo "shasum is required to verify the release." >&2; exit 1; }
  repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
  gh release download "$release" -R "$repo" \
    -p 'TailCraft-*.jar' -p SHA256SUMS -D "$tmp"
  jars=("$tmp"/TailCraft-*.jar)
  [ ${#jars[@]} -eq 1 ] && [ -f "${jars[0]}" ] || { echo "Expected exactly one TailCraft jar in release $release." >&2; exit 1; }
  jar=${jars[0]}; name=${jar##*/}
  [ -f "$tmp/SHA256SUMS" ] || { echo "Release $release has no SHA256SUMS." >&2; exit 1; }
  line=$(awk -v f="$name" '$2==f || $2=="*" f' "$tmp/SHA256SUMS")
  [ -n "$line" ] && [ "$(wc -l <<<"$line")" -eq 1 ] || { echo "SHA256SUMS has no single line for $name." >&2; exit 1; }
  (cd "$tmp" && shasum -a 256 -c - <<<"$line" >/dev/null) || { echo "Checksum mismatch for $name; nothing was installed." >&2; exit 1; }
fi

# 2. Check the server: the bundled helpers are Linux x86_64 and aarch64 binaries.
ssh "$host" bash -s -- "$dir" <<'EOF'
set -e; d=$1
case "$(uname -s)/$(uname -m)" in Linux/x86_64|Linux/aarch64) ;; *) echo "TailCraft needs Linux x86_64 or Linux aarch64; this server is $(uname -sm)." >&2; exit 1 ;; esac
[ -d "$d/plugins" ] || { echo "No plugins/ folder in $d. Pass the folder that holds the Paper jar." >&2; exit 1; }
ls "$d"/*.jar >/dev/null 2>&1 || echo "Warning: no server jar found in $d." >&2
EOF

# 3. Without --release, build locally (after the server check, so a bad server fails fast).
if [ -z "$release" ]; then
  cd "$(dirname "$0")/../plugin"
  [ -d /opt/homebrew/opt/openjdk@21 ] && export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@21}"
  ./gradlew -q build
  # shellcheck disable=SC2012
  jar=$PWD/$(ls -t build/libs/TailCraft-*.jar | head -1)
fi

# 4. Install under a fixed name so an upgrade never leaves two copies.
scp -q "$jar" "$host:$dir/plugins/TailCraft.jar.new"
ssh "$host" bash -s -- "$dir" "$svc" <<'EOF'
set -e; d=$1; svc=$2
rm -f "$d"/plugins/TailcatGate*.jar "$d"/plugins/TailCraft-*.jar
mv "$d/plugins/TailCraft.jar.new" "$d/plugins/TailCraft.jar"
chown --reference="$d/plugins" "$d/plugins/TailCraft.jar" 2>/dev/null || true
if [ -z "$svc" ]; then
  echo "Installed $d/plugins/TailCraft.jar. Restart the server (a full stop and start, not /reload)."
  exit 0
fi
systemctl restart "$svc"
line=$(grep -m1 "\[TailCraft\] Helper ready at address" < <(timeout 120 tail -n0 -F "$d/logs/latest.log" 2>/dev/null </dev/null)) ||
  { echo "Restarted $svc, but the helper did not report ready within 120 s. Check $d/logs/latest.log." >&2; exit 1; }
echo "$line"
echo "Installed and running. Next, in the server console: tailcraft invite"
EOF

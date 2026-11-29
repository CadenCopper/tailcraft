#!/bin/bash
# TailCraft setup for Linux and macOS: lets you join a friend's Minecraft server.
#
# What it does when you run it with the server's address:
#   1. Checks that port 25565 on this computer is free.
#   2. Downloads tailcat, Tailscale's open-source tunnel program, and checks its SHA-256 fingerprint
#      (Linux: from github.com/tailscale/tailcat, against the fingerprints written below;
#       macOS: from the TailCraft release, against that release's SHA256SUMS).
#   3. Puts it in ~/.local/share/tailcraft (Linux) or ~/Library/Application Support/TailCraft (macOS),
#      with watchdog.sh, which restarts the tunnel if it stops working.
#   4. Makes your key (or reuses it) and shows the public half for you to send to the server owner.
#   5. Adds a background service that starts the tunnel when you log in
#      (systemd user service tailcraft.service on Linux, LaunchAgent dev.cadencopper.tailcraft on macOS).
# It never uses sudo and changes nothing outside your own user account.
# Run it with --uninstall to remove all of it again.
# A plain-language guide: https://github.com/CadenCopper/tailcraft/blob/main/docs/FRIENDS.md
#
# Usage:
#   curl -fsSL '<this script url>' | bash -s -- '<address>'
#   curl -fsSL '<this script url>' | bash -s -- --uninstall [--remove-key]
# With TAILCRAFT_SOURCE_ONLY=1 this file only defines functions (tests).
#
# Mirrors join/join.ps1; docs/DEVELOPMENT.md lists the tailcat CLI facts both rely on. The client key
# lives in tailcat's config dir: ~/.config/tailcat/keys on Linux, ~/Library/Application Support/tailcat/keys on macOS.
# Written for bash 3.2 (macOS /bin/bash): no associative arrays, mapfile, ${v,,} or |&.

# The release workflow fills this in; macOS binaries come from that release.
TAILCRAFT_VERSION="@VERSION@"
TC_TAILCAT_VERSION=0.8.0
TC_LABEL=dev.cadencopper.tailcraft
TC_PORT=25565

# Same rule as the plugin's InviteBuilder.isSafeAddress. No leading '-' so it can never be read as a flag.
tc_valid_address() {
  local LC_ALL=C re='^[A-Za-z0-9._:][A-Za-z0-9._:-]*$'
  [[ $1 =~ $re ]]
}

tc_platform() {
  local os arch
  read -r os arch <<< "$(uname -sm)"
  case "$os/$arch" in
    Linux/x86_64 | Linux/amd64) echo linux-amd64 ;;
    Linux/aarch64 | Linux/arm64) echo linux-arm64 ;;
    Linux/armv7* | Linux/armv8l) echo linux-armv7 ;;
    Darwin/x86_64) echo darwin-amd64 ;;
    Darwin/arm64) echo darwin-arm64 ;;
    *) echo "TailCraft does not support this system yet ($os $arch)." >&2; return 1 ;;
  esac
}

# False while TAILCRAFT_VERSION is still the placeholder (matched by its '@' so the release
# substitution cannot rewrite this check too).
tc_released() {
  case $TAILCRAFT_VERSION in '' | *@*) return 1 ;; esac
}

tc_release_url() {
  tc_released && echo "https://github.com/CadenCopper/tailcraft/releases/download/v${TAILCRAFT_VERSION#v}"
}

tc_download() { curl -fsSL --retry 2 -o "$2" "$1"; }

tc_sha256_file() {
  if command -v sha256sum > /dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'
}

tc_tailcat_url() {
  case $1 in
    linux-*) echo "https://github.com/tailscale/tailcat/releases/download/v$TC_TAILCAT_VERSION/tailcat_${TC_TAILCAT_VERSION}_linux_${1#linux-}.tar.gz" ;;
    darwin-*) tc_released && echo "$(tc_release_url)/tailcat-$1" ;;
    *) return 1 ;;
  esac
}

# Linux: from tailcat v0.8.0's checksums.txt. macOS: from our release's SHA256SUMS (downloaded).
tc_tailcat_sha256() {
  local f s re='^[0-9a-f]{64}$'
  case $1 in
    linux-amd64) echo 46a243659c28249f42702ecad4af136a388d5c8f7a77a7eaaa77f98495d5ba61 ;;
    linux-arm64) echo 15146751ae42730c93fa13ebf609c462c8d167bcfda0b67f8f9c337eb4981e99 ;;
    linux-armv7) echo 9800b51d054fca66aacf9d44ea48f42a7adb88707648fa2ace1260391f1bef26 ;;
    darwin-*)
      tc_released && f=$(mktemp) || return 1
      tc_download "$(tc_release_url)/SHA256SUMS" "$f" &&
        s=$(awk -v n="tailcat-$1" '{f = $2; sub(/^\*/, "", f)} f == n {print $1; exit}' "$f")
      rm -f "$f"
      [[ $s =~ $re ]] && echo "$s"
      ;;
    *) return 1 ;;
  esac
}

tc_install_dir() {
  case $1 in
    darwin-*) echo "$HOME/Library/Application Support/TailCraft" ;;
    *) echo "${XDG_DATA_HOME:-$HOME/.local/share}/tailcraft" ;;
  esac
}

tc_key_dir() {
  case $1 in
    darwin-*) echo "$HOME/Library/Application Support/tailcat/keys" ;;
    *) echo "${XDG_CONFIG_HOME:-$HOME/.config}/tailcat/keys" ;;
  esac
}

tc_service_file() {
  case $1 in
    darwin-*) echo "$HOME/Library/LaunchAgents/$TC_LABEL.plist" ;;
    *) echo "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/tailcraft.service" ;;
  esac
}

# tc_service_file_content <platform> <install dir> <address>
tc_service_file_content() {
  case $1 in
    darwin-*)
      cat << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$TC_LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$2/watchdog.sh</string><string>$3</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
</dict>
</plist>
EOF
      ;;
    *)
      cat << EOF
[Unit]
Description=TailCraft tunnel to the Minecraft server

[Service]
ExecStart=${BASH:-/bin/bash} "$2/watchdog.sh" $3
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
EOF
      ;;
  esac
}

# tc_service_start <platform>: (re)starts the installed service or agent.
tc_service_start() {
  case $1 in
    darwin-*)
      launchctl bootout "gui/$(id -u)/$TC_LABEL" 2> /dev/null
      launchctl bootstrap "gui/$(id -u)" "$(tc_service_file "$1")"
      ;;
    *) systemctl --user daemon-reload && systemctl --user enable --now tailcraft.service ;;
  esac
}

# tc_service_stop <platform> <install dir> [disable]: stops the service, its watchdog and any
# forward it left behind. Safe when nothing is installed.
tc_service_stop() {
  case $1 in
    darwin-*) launchctl bootout "gui/$(id -u)/$TC_LABEL" 2> /dev/null ;;
    *)
      if [ "${3:-}" = disable ]; then
        systemctl --user disable --now tailcraft.service 2> /dev/null
      else
        systemctl --user stop tailcraft.service 2> /dev/null
      fi
      ;;
  esac
  pkill -f "$2/tailcat forward" 2> /dev/null
  return 0
}

tc_has_client_key() {
  "$1" genkey --list 2> /dev/null | tr -d ' \t\r' | grep -qx client-default
}

# Prints the client public key (nodekey:...). NEVER regenerates an existing client-default:
# the owner's approval is tied to that key.
tc_client_key() {
  local out
  if tc_has_client_key "$1"; then
    out=$("$1" printpub 2>&1)
  else
    out=$("$1" genkey --client --key=client-default 2>&1)
  fi
  printf '%s\n' "$out" | tr -d '\r' | grep -E -m1 '^nodekey:[0-9a-f]{64}$'
}

# Succeeds only if client-default is gone afterwards.
tc_remove_key() {
  "$1" genkey --delete --key=client-default > /dev/null 2>&1
  ! tc_has_client_key "$1"
}

# --- Watchdog. These functions are also written into <install dir>/watchdog.sh. ---

# tc_varint_at <index> <byte>...: prints "<value> <next index>"; fails if the bytes end first.
tc_varint_at() {
  local i=$(($1 + 1)) n=0 s=0 x
  shift
  while [ "$i" -le $# ] && [ "$s" -le 28 ]; do
    x=${!i}
    i=$((i + 1))
    n=$((n | ((x & 127) << s)))
    if [ $((x & 128)) -eq 0 ]; then
      echo "$n $((i - 1))"
      return 0
    fi
    s=$((s + 7))
  done
  return 1
}

# Handshake (id 0, protocol -1, host localhost, port 25565, next state 1 = status), then a status request.
tc_slp_request() {
  printf '\023\000\377\377\377\377\017\011localhost\143\335\001\001\000'
}

# tc_slp_ok <file>: true if the file starts with a complete status response: packet id 0 and a JSON
# string that fills the packet and mentions "version".
tc_slp_ok() {
  local f=$1 size b len start end r
  [ -f "$f" ] || return 1
  size=$(wc -c < "$f")
  read -r -a b <<< "$(head -c 12 "$f" | od -An -tu1 -v)"
  r=$(tc_varint_at 0 "${b[@]}") || return 1
  len=${r% *} start=${r#* }
  end=$((start + len))
  [ "$len" -ge 2 ] && [ "$size" -ge "$end" ] && [ "${b[$start]}" = 0 ] || return 1
  r=$(tc_varint_at $((start + 1)) "${b[@]}") || return 1
  [ $((${r% *} + ${r#* })) -eq "$end" ] || return 1
  head -c "$end" "$f" | LC_ALL=C grep -aq '"version"'
}

# A plain TCP connect always succeeds (the listener is local), so ask Minecraft for its status.
# Minecraft keeps the connection open after replying, so read in the background and poll the reply.
tc_slp_probe() {
  local f r k rc=1 n=0
  f=$(mktemp) || return 1
  if exec 3<> "/dev/tcp/127.0.0.1/${TAILCRAFT_PROBE_PORT:-25565}"; then
    tc_slp_request >&3
    cat <&3 > "$f" &
    r=$!
    exec 3<&-
    (sleep 5 && kill "$r") 2> /dev/null &
    k=$!
    while [ "$n" -lt 25 ]; do
      if tc_slp_ok "$f"; then rc=0; break; fi
      kill -0 "$r" 2> /dev/null || break
      sleep 0.2 2> /dev/null || sleep 1
      n=$((n + 1))
    done
    tc_slp_ok "$f" && rc=0
    kill "$r" "$k" 2> /dev/null
    wait "$r" "$k" 2> /dev/null # reaps them quietly; otherwise bash logs "Terminated" every probe
  fi 2> /dev/null
  rm -f "$f"
  return $rc
}

# tc_watchdog <address> <tailcat>: runs the forward and restarts it when it exits or after 2 failed pings
# (the server forgets a client when it restarts, and the old forward never recovers).
tc_watchdog() {
  local addr=$1 exe=$2 interval=${TAILCRAFT_INTERVAL:-30} pid='' alive failures=0
  # A forward orphaned by a killed watchdog would hold the port: never run two.
  pkill -f "$exe forward" 2> /dev/null
  trap '[ -n "$pid" ] && kill "$pid" 2> /dev/null; exit 0' TERM INT
  while :; do
    alive=0
    if [ -n "$pid" ] && kill -0 "$pid" 2> /dev/null; then alive=1; fi
    if [ "$alive" = 1 ]; then
      if tc_slp_probe; then failures=0; else failures=$((failures + 1)); fi
    fi
    if [ "$alive" = 0 ] || [ "$failures" -ge 2 ]; then
      if [ "$alive" = 1 ]; then
        kill "$pid" 2> /dev/null
        wait "$pid" 2> /dev/null
      fi
      echo "$(date '+%Y-%m-%dT%H:%M:%S') starting tailcat forward (was running: $alive, failed pings: $failures)"
      "$exe" forward "$addr" 25565 < /dev/null &
      pid=$!
      failures=0
    fi
    sleep "$interval" &
    wait $!
  done
}

tc_write_watchdog() {
  {
    echo '#!/bin/bash'
    echo '# TailCraft watchdog, written by join.sh: runs tailcat forward and restarts it when a'
    echo '# Minecraft status ping through it stops answering. Usage: watchdog.sh <address>'
    declare -f tc_varint_at tc_slp_request tc_slp_ok tc_slp_probe tc_watchdog
    # shellcheck disable=SC2016 # written literally into watchdog.sh
    echo 'tc_watchdog "$1" "$(cd "$(dirname "$0")" && pwd)/tailcat"'
  } > "$1/watchdog.sh" && chmod 755 "$1/watchdog.sh"
}

# --- Install and uninstall ---

# Progress for the friend. On stderr, because tc_install_files' stdout is the key.
tc_say() { echo "$@" >&2; }

# tc_service_name <platform>: what the friend will see in their service manager.
tc_service_name() {
  case $1 in
    darwin-*) echo "a LaunchAgent named $TC_LABEL" ;;
    *) echo 'a systemd user service named tailcraft.service' ;;
  esac
}

# tc_install_files <platform> <install dir> <address> <url> <sha256> <scratch dir>: prints the key.
tc_install_files() {
  local plat=$1 dir=$2 addr=$3 url=$4 sha=$5 tmp=$6 bin pub file
  sleep 1 # let the stopped forward free the port
  tc_say "[1/5] Checking that port $TC_PORT on this computer is free for the tunnel..."
  if (exec 3<> "/dev/tcp/127.0.0.1/$TC_PORT") 2> /dev/null; then
    tc_say "      Something else is already using port $TC_PORT (often a Minecraft server on this computer). Close it and run the same line again."
    return 1
  fi
  tc_say '      OK.'
  tc_say "[2/5] Downloading tailcat $TC_TAILCAT_VERSION, the open-source tunnel program from Tailscale:"
  tc_say "      $url"
  if ! tc_download "$url" "$tmp/download"; then
    tc_say '      Could not download tailcat. Check your internet connection and run the same line again.'
    return 1
  fi
  if [ "$(tc_sha256_file "$tmp/download")" != "$sha" ]; then
    tc_say '      The downloaded tailcat does not match the expected checksum (its SHA-256 fingerprint), so nothing was installed. Try again later, or ask the server owner.'
    return 1
  fi
  tc_say '      OK: its SHA-256 fingerprint matches the expected one.'
  case $plat in
    linux-*)
      tar -xzf "$tmp/download" -C "$tmp" tailcat || return 1
      bin=$tmp/tailcat
      ;;
    *) bin=$tmp/download ;;
  esac
  tc_say "[3/5] Putting tailcat and a small restart helper (watchdog.sh) in $dir"
  chmod 755 "$bin" && mkdir -p "$dir" && mv -f "$bin" "$dir/tailcat" && tc_write_watchdog "$dir" || return 1

  tc_say '[4/5] Getting your key. Its private half stays on this computer; you only send the public half.'
  if ! pub=$(tc_client_key "$dir/tailcat"); then
    tc_say '      Could not read your public key.'
    return 1
  fi

  tc_say "[5/5] Starting the tunnel in the background: $(tc_service_name "$plat"), which runs when you log in."
  file=$(tc_service_file "$plat")
  if ! { mkdir -p "$(dirname "$file")" && tc_service_file_content "$plat" "$dir" "$addr" > "$file" && tc_service_start "$plat" >&2; }; then
    tc_say '      Could not start the TailCraft service.'
    return 1
  fi
  echo "$pub"
}

tc_install() {
  local addr=$1 plat dir url sha tmp had=0 pub rc
  if ! tc_valid_address "$addr"; then
    echo 'That address has characters that are not allowed. Ask the server owner for a new invite.' >&2
    return 1
  fi
  plat=$(tc_platform) || return 1
  case $plat in
    linux-*)
      if ! systemctl --user show-environment > /dev/null 2>&1; then
        echo 'TailCraft needs a systemd user session (most desktop Linux has one).' >&2
        return 1
      fi
      ;;
  esac
  if ! sha=$(tc_tailcat_sha256 "$plat") || ! url=$(tc_tailcat_url "$plat"); then
    echo 'macOS friends need a public TailCraft release; ask the server owner.' >&2
    return 1
  fi

  dir=$(tc_install_dir "$plat")
  echo
  echo "Setting up TailCraft for the server at $addr"
  echo 'No sudo or admin rights are used. Nothing outside your own user account is changed.'
  echo
  [ -f "$(tc_service_file "$plat")" ] && had=1
  # Stop our own service first so its forward does not count as a port conflict.
  tc_service_stop "$plat" "$dir"
  tmp=$(mktemp -d) || return 1
  pub=$(tc_install_files "$plat" "$dir" "$addr" "$url" "$sha" "$tmp")
  rc=$?
  rm -rf "$tmp"
  if [ "$rc" -ne 0 ]; then
    # Do not leave a friend who had a working setup with nothing running.
    if [ "$had" = 1 ]; then
      tc_service_start "$plat" > /dev/null 2>&1 || echo 'Could not restart the old TailCraft service.' >&2
    fi
    return 1
  fi

  echo
  if { printf '%s' "$pub" | pbcopy || printf '%s' "$pub" | wl-copy || printf '%s' "$pub" | xclip -selection clipboard; } 2> /dev/null; then
    echo 'Done. Your key (also copied to your clipboard):'
  else
    echo 'Done. Your key:'
  fi
  echo "Your key: $pub"
  echo
  echo 'Next:'
  echo '  1. Send that key to the server owner. It is safe to share.'
  echo '  2. In Minecraft: Multiplayer > Add Server > Server Address: localhost'
  echo '  3. Join once the owner says you are added. The first time can take up to 90 seconds.'
  echo "To remove TailCraft later, run the same line again with the address replaced by --uninstall."
}

# tc_uninstall <remove key: 0|1>
tc_uninstall() {
  local plat dir
  plat=$(tc_platform) || return 1
  dir=$(tc_install_dir "$plat")
  tc_service_stop "$plat" "$dir" disable
  rm -f "$(tc_service_file "$plat")"
  case $plat in linux-*) systemctl --user daemon-reload 2> /dev/null ;; esac
  if [ "$1" = 1 ]; then
    if [ -x "$dir/tailcat" ] && tc_remove_key "$dir/tailcat"; then
      echo 'Your tailcat key was deleted.'
    else
      echo "Could not delete your tailcat key. It is still in $(tc_key_dir "$plat")."
    fi
  fi
  rm -rf "$dir"
  echo "TailCraft removed: the tunnel is stopped, its background service is deleted, and so is $dir."
}

tc_main() {
  if [ "${1:-}" = --uninstall ] && [ $# -le 2 ]; then
    case ${2:-} in
      '') tc_uninstall 0; return ;;
      --remove-key) tc_uninstall 1; return ;;
    esac
  elif [ $# -eq 1 ]; then
    tc_install "$1"
    return
  fi
  echo "Usage: bash join.sh '<address>'   or   bash join.sh --uninstall [--remove-key]" >&2
  return 1
}

# Children must not read stdin: under `curl | bash` that is the rest of this script.
if [ "${TAILCRAFT_SOURCE_ONLY:-}" != 1 ]; then
  tc_main "$@" < /dev/null
  exit $?
fi

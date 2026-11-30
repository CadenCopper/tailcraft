#!/usr/bin/env bats
# Tests for join.sh. Run from the repo root: bats join/join.bats   (brew install bats-core shellcheck)

KEY="nodekey:$(printf '%064d' 0)"

setup() {
  JOIN="$BATS_TEST_DIRNAME/join.sh"
  STUB="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$STUB" "$BATS_TEST_TMPDIR/home"
  export HOME="$BATS_TEST_TMPDIR/home"
  export XDG_DATA_HOME="$HOME/data" XDG_CONFIG_HOME="$HOME/config"
  export TC_LOG="$BATS_TEST_TMPDIR/calls.log" KEY
  : > "$TC_LOG"
  PATH="$STUB:$PATH"
  TAILCRAFT_SOURCE_ONLY=1 source "$JOIN"
}

teardown() {
  pkill -f "$BATS_TEST_TMPDIR" 2>/dev/null || true
}

# stub <name> <body>: a command on PATH that logs "<name> <args>" and then runs <body>.
stub() {
  printf '#!/bin/bash\necho "%s $*" >> "$TC_LOG"\n%s\n' "$1" "$2" > "$STUB/$1"
  chmod +x "$STUB/$1"
}

# A Linux machine with a systemd user session, a clipboard, and a fake tailcat release.
linux_env() {
  stub uname 'echo Linux x86_64'
  stub systemctl 'exit 0'
  stub pbcopy 'cat > "$TC_LOG.clip"'
  mkdir -p "$BATS_TEST_TMPDIR/pkg"
  cat > "$BATS_TEST_TMPDIR/pkg/tailcat" <<'EOF'
#!/bin/bash
echo "tailcat $*" >> "$TC_LOG"
k="$HOME/keys/client-default"
case "$*" in
  'genkey --list') [ -f "$k" ] && echo client-default ;;
  'genkey --client --key=client-default') mkdir -p "$HOME/keys"; touch "$k"; echo "# wrote file to $k"; echo "$KEY" ;;
  printpub) echo "$KEY" ;;
  'genkey --delete --key=client-default') rm -f "$k" ;;
  forward*) exec sleep 30 ;;
esac
EOF
  chmod +x "$BATS_TEST_TMPDIR/pkg/tailcat"
  COPYFILE_DISABLE=1 tar -czf "$BATS_TEST_TMPDIR/tc.tar.gz" -C "$BATS_TEST_TMPDIR/pkg" tailcat
  tc_download() { echo "download $1" >> "$TC_LOG"; cp "$BATS_TEST_TMPDIR/tc.tar.gz" "$2"; }
  tc_tailcat_sha256() { tc_sha256_file "$BATS_TEST_TMPDIR/tc.tar.gz"; }
}

junk_download() {
  tc_download() { echo "download $1" >> "$TC_LOG"; echo junk > "$2"; }
}

# --- address ---

@test "tc_valid_address accepts tailcat short addresses and DNS names" {
  tc_valid_address 'tcAbC-_9'
  tc_valid_address 'x.example.com'
}

@test "tc_valid_address rejects flags, spaces, shell characters and empty" {
  for a in '-x' 'a b' 'a;b' "a'b" 'a`b' 'a$b' '' 'é' $'a\nb'; do
    run tc_valid_address "$a"
    [ "$status" -ne 0 ] || { echo "accepted: $a"; return 1; }
  done
}

# --- platform and downloads ---

@test "tc_platform maps uname to a release platform" {
  stub uname 'echo Linux x86_64'
  run tc_platform
  [ "$status" -eq 0 ] && [ "$output" = linux-amd64 ]
  stub uname 'echo Darwin arm64'
  run tc_platform
  [ "$status" -eq 0 ] && [ "$output" = darwin-arm64 ]
  stub uname 'echo FreeBSD amd64'
  run tc_platform
  [ "$status" -ne 0 ]
}

@test "tc_tailcat_sha256 pins every Linux tarball" {
  for p in linux-amd64 linux-arm64 linux-armv7; do
    [[ $(tc_tailcat_sha256 "$p") =~ ^[0-9a-f]{64}$ ]] || false
    [ "$(tc_tailcat_url "$p")" = "https://github.com/tailscale/tailcat/releases/download/v0.8.0/tailcat_0.8.0_linux_${p#linux-}.tar.gz" ]
  done
}

# --- status ping ---

@test "tc_slp_request matches deploy/slp.py's handshake and status request" {
  want=$(cd "$BATS_TEST_DIRNAME/../deploy" && python3 -c '
import slp
h = b"localhost"
print((slp.packet(b"\x00" + slp.varint(0xFFFFFFFF) + slp.varint(len(h)) + h + (25565).to_bytes(2, "big") + b"\x01") + slp.packet(b"\x00")).hex())')
  [ "$(tc_slp_request | od -An -tx1 -v | tr -d ' \n')" = "$want" ]
}

@test "tc_slp_ok accepts a real server reply and rejects empty and short files" {
  tc_slp_ok "$BATS_TEST_DIRNAME/fixtures/slp-reply.bin"
  : > "$BATS_TEST_TMPDIR/empty"
  run tc_slp_ok "$BATS_TEST_TMPDIR/empty"
  [ "$status" -ne 0 ]
  head -c 3 "$BATS_TEST_DIRNAME/fixtures/slp-reply.bin" > "$BATS_TEST_TMPDIR/short"
  run tc_slp_ok "$BATS_TEST_TMPDIR/short"
  [ "$status" -ne 0 ]
}

@test "tc_slp_probe gets a reply from a server that keeps the connection open" {
  python3 -I -c '
import socket, sys, time
s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen(1)
open(sys.argv[2] + ".tmp", "w").write(str(s.getsockname()[1]))
import os; os.rename(sys.argv[2] + ".tmp", sys.argv[2])
c, _ = s.accept(); c.recv(100); c.sendall(open(sys.argv[1], "rb").read()); time.sleep(10)
' "$BATS_TEST_DIRNAME/fixtures/slp-reply.bin" "$BATS_TEST_TMPDIR/port" 3>&- &
  srv=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -f "$BATS_TEST_TMPDIR/port" ] && break; sleep 0.2; done
  TAILCRAFT_PROBE_PORT=$(cat "$BATS_TEST_TMPDIR/port") run tc_slp_probe
  kill "$srv"
  [ "$status" -eq 0 ]
  TAILCRAFT_PROBE_PORT=1 run tc_slp_probe
  [ "$status" -ne 0 ]
}

@test "the watchdog runs tailcat forward and restarts it after 2 failed pings" {
  linux_env
  dir="$BATS_TEST_TMPDIR/wd"
  mkdir -p "$dir"
  cp "$BATS_TEST_TMPDIR/pkg/tailcat" "$dir/tailcat"
  tc_write_watchdog "$dir"
  /bin/bash -n "$dir/watchdog.sh"
  TAILCRAFT_INTERVAL=0.2 TAILCRAFT_PROBE_PORT=1 /bin/bash "$dir/watchdog.sh" tcAbC 3>&- >/dev/null 2>&1 &
  wd=$!
  sleep 3
  kill "$wd"
  [ "$(grep -c '^tailcat forward tcAbC 25565$' "$TC_LOG")" -ge 2 ]
}

# --- install ---

@test "install: a fresh Linux install sets up the service and prints the key" {
  linux_env
  run tc_install tcAbC-_9
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"Your key: $KEY"* ]] || false
  [ "$(cat "$TC_LOG.clip")" = "$KEY" ]
  [ "$(printf '%s\n' "$output" | grep -o '^\[[0-9]/5\]' | tr -d '\n')" = '[1/5][2/5][3/5][4/5][5/5]' ]
  [[ $output == *github.com/tailscale/tailcat* ]] || false
  grep -q '^tailcat genkey --client --key=client-default$' "$TC_LOG"
  [ -x "$XDG_DATA_HOME/tailcraft/tailcat" ]
  /bin/bash -n "$XDG_DATA_HOME/tailcraft/watchdog.sh"
  unit="$XDG_CONFIG_HOME/systemd/user/tailcraft.service"
  grep -q '^Restart=always$' "$unit"
  grep -q "watchdog.sh\" tcAbC-_9\$" "$unit"
  grep -q '^systemctl --user enable --now tailcraft.service$' "$TC_LOG"
}

@test "install: an existing client key is reused, never regenerated" {
  linux_env
  mkdir -p "$HOME/keys" && touch "$HOME/keys/client-default"
  run tc_install tcAbC
  [ "$status" -eq 0 ]
  [[ $output == *"Your key: $KEY"* ]] || false
  grep -q '^tailcat printpub$' "$TC_LOG"
  ! grep -q 'genkey --client' "$TC_LOG"
}

@test "install: a checksum mismatch exits non-zero and leaves no install dir" {
  linux_env
  junk_download
  tc_tailcat_sha256() { echo 23c0b1887a5ec422f0d18a9c52b4f5357815febdaae738a1eb54036d10bd9ee6; }
  run tc_install tcAbC
  [ "$status" -ne 0 ]
  [[ $output == *checksum* ]] || false
  [ ! -e "$XDG_DATA_HOME/tailcraft" ]
}

@test "install: a failed re-install starts the old service again" {
  linux_env
  junk_download
  mkdir -p "$XDG_CONFIG_HOME/systemd/user" "$XDG_DATA_HOME/tailcraft"
  echo old > "$XDG_CONFIG_HOME/systemd/user/tailcraft.service"
  echo old > "$XDG_DATA_HOME/tailcraft/tailcat"
  run tc_install tcAbC
  [ "$status" -ne 0 ]
  grep -q '^systemctl --user stop tailcraft.service$' "$TC_LOG"
  grep -q '^systemctl --user enable --now tailcraft.service$' "$TC_LOG"
  [ "$(cat "$XDG_DATA_HOME/tailcraft/tailcat")" = old ]
}

@test "install: without a systemd user session it stops before downloading" {
  linux_env
  stub systemctl 'exit 1'
  run tc_install tcAbC
  [ "$status" -eq 1 ]
  [ "$output" = 'TailCraft needs a systemd user session (most desktop Linux has one).' ]
  ! grep -q '^download' "$TC_LOG"
  [ -z "$(find "$HOME" -mindepth 1)" ]
}

@test "install: macOS without a public release stops before installing anything" {
  stub uname 'echo Darwin arm64'
  tc_download() { echo "download $1" >> "$TC_LOG"; return 22; }
  run tc_install tcAbC
  [ "$status" -eq 1 ]
  [ "$output" = 'macOS friends need a public TailCraft release; ask the server owner.' ]
  ! grep -q '^download' "$TC_LOG"
  TAILCRAFT_VERSION=9.9.9 run tc_install tcAbC
  [ "$status" -eq 1 ]
  [ "$output" = 'macOS friends need a public TailCraft release; ask the server owner.' ]
  grep -q '^download https://github.com/CadenCopper/tailcraft/releases/download/v9.9.9/SHA256SUMS$' "$TC_LOG"
  [ -z "$(find "$HOME" -mindepth 1)" ]
}

@test "install: a bad address is refused" {
  run tc_install 'a;b'
  [ "$status" -eq 1 ]
  [[ $output == *'not allowed'* ]] || false
}

# --- uninstall ---

@test "uninstall --remove-key removes the service, the install dir and the key" {
  linux_env
  run tc_install tcAbC
  [ "$status" -eq 0 ]
  run tc_main --uninstall --remove-key
  [ "$status" -eq 0 ]
  [[ $output == *'Your tailcat key was deleted.'* ]] || false
  grep -q '^systemctl --user disable --now tailcraft.service$' "$TC_LOG"
  [ ! -e "$XDG_DATA_HOME/tailcraft" ]
  [ ! -e "$XDG_CONFIG_HOME/systemd/user/tailcraft.service" ]
  [ ! -e "$HOME/keys/client-default" ]
}

@test "uninstall without --remove-key keeps the key" {
  linux_env
  run tc_install tcAbC
  [ "$status" -eq 0 ]
  run tc_main --uninstall
  [ "$status" -eq 0 ]
  [ -e "$HOME/keys/client-default" ]
  [ ! -e "$XDG_DATA_HOME/tailcraft" ]
}

# --- lint ---

@test "join.sh is shellcheck-clean and parses with /bin/bash" {
  shellcheck -s bash "$JOIN"
  /bin/bash -n "$JOIN"
}

# docs/FRIENDS.md tells cautious friends to save join.sh, read it, then run `bash join.sh '<address>'`.
@test "a saved copy runs with bash join.sh: wrong arguments print usage and change nothing" {
  run env -u TAILCRAFT_SOURCE_ONLY /bin/bash "$JOIN"
  [ "$status" -eq 1 ]
  [[ $output == *"Usage: bash join.sh '<address>'"* ]] || false
  run env -u TAILCRAFT_SOURCE_ONLY /bin/bash "$JOIN" 'a;b'
  [ "$status" -eq 1 ]
  [[ $output == *"not allowed"* ]] || false
}

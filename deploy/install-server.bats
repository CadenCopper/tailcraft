#!/usr/bin/env bats
# gh, ssh and scp are stubbed on PATH; each logs its call to $LOG.

setup() {
  STUB=$BATS_TEST_TMPDIR/bin; LOG=$BATS_TEST_TMPDIR/calls; export LOG
  mkdir -p "$STUB"; : > "$LOG"
  cat > "$STUB/gh" <<'S'
#!/usr/bin/env bash
echo "gh $*" >> "$LOG"
case "$1 $2" in
  "repo view") echo owner/repo;;
  "release download")
    while [ $# -gt 0 ]; do [ "$1" = -D ] && d=$2; shift; done
    printf 'jar-bytes' > "$d/TailCraft-0.2.0.jar"
    sha=$(printf 'jar-bytes' | shasum -a 256 | cut -d' ' -f1)
    [ -z "${GH_TAMPER:-}" ] || sha=$(printf 'x' | shasum -a 256 | cut -d' ' -f1)
    if [ -z "${GH_NOLINE:-}" ]; then echo "$sha  TailCraft-0.2.0.jar" > "$d/SHA256SUMS"; else echo "$sha  other.jar" > "$d/SHA256SUMS"; fi
    [ -z "${GH_TWO:-}" ] || cp "$d/TailCraft-0.2.0.jar" "$d/TailCraft-0.2.1.jar";;
esac
S
  cat > "$STUB/ssh" <<'S'
#!/usr/bin/env bash
echo "ssh $*" >> "$LOG"; cat >/dev/null
S
  cat > "$STUB/scp" <<'S'
#!/usr/bin/env bash
echo "scp $*" >> "$LOG"
S
  chmod +x "$STUB"/*
  export PATH=$STUB:$PATH
  S=$BATS_TEST_DIRNAME/install-server.sh
}

@test "a tampered jar exits 1 and never calls scp or ssh" {
  GH_TAMPER=1 run "$S" --release v0.2.0 host /srv/mc
  [ "$status" -eq 1 ]
  ! grep -q '^scp' "$LOG"; ! grep -q '^ssh' "$LOG"
}

@test "a jar with no line in SHA256SUMS is refused" {
  GH_NOLINE=1 run "$S" --release v0.2.0 host /srv/mc
  [ "$status" -eq 1 ]; ! grep -q '^scp' "$LOG"
}

@test "two matching jars are refused" {
  GH_TWO=1 run "$S" --release v0.2.0 host /srv/mc
  [ "$status" -eq 1 ]; ! grep -q '^scp' "$LOG"
}

@test "a bad release argument is refused before gh runs" {
  run "$S" --release 'v1;rm' host /srv/mc
  [ "$status" -eq 1 ]; [ ! -s "$LOG" ]
}

@test "a good jar is copied to TailCraft.jar.new, repo from gh repo view" {
  run "$S" --release v0.2.0 host /srv/mc
  [ "$status" -eq 0 ]
  grep -q 'release download v0.2.0 -R owner/repo -p TailCraft-\*.jar -p SHA256SUMS' "$LOG"
  grep -q '^scp .*TailCraft-0.2.0.jar host:/srv/mc/plugins/TailCraft.jar.new' "$LOG"
}

@test "a missing server dir exits 1 with the usage message and calls nothing" {
  run "$S" --release v0.2.0 host
  [ "$status" -eq 1 ]; [[ $output == *usage* ]] || false; [ ! -s "$LOG" ]
}

@test "--release after the positionals is honoured" {
  run "$S" host /srv/mc svc --release v0.2.0
  [ "$status" -eq 0 ]
  grep -q '^scp .*TailCraft-0.2.0.jar host:/srv/mc/plugins/TailCraft.jar.new' "$LOG"
  grep -q '^ssh host bash -s -- /srv/mc svc' "$LOG"
}

@test "--release with no value is a usage error, nothing called" {
  run "$S" host /srv/mc --release
  [ "$status" -eq 1 ]; [[ $output == *usage* ]] || false; [ ! -s "$LOG" ]
}

@test "an unknown flag is a usage error, nothing called" {
  run "$S" --relese v0.2.0 host /srv/mc
  [ "$status" -eq 1 ]; [[ $output == *usage* ]] || false; [ ! -s "$LOG" ]
}

@test "too many positionals is a usage error, nothing called" {
  run "$S" a b c d
  [ "$status" -eq 1 ]; [[ $output == *usage* ]] || false; [ ! -s "$LOG" ]
}

@test "--release with an empty value is a usage error, nothing called" {
  run "$S" host /srv/mc --release ""
  [ "$status" -eq 1 ]; [[ $output == *usage* ]] || false; [ ! -s "$LOG" ]
}

@test "a repeated --release is a usage error, nothing called" {
  run "$S" --release v0.2.0 host /srv/mc --release v0.2.1
  [ "$status" -eq 1 ]; [[ $output == *usage* ]] || false; [ ! -s "$LOG" ]
}

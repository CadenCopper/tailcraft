#!/usr/bin/env bats
# helper/notices.sh against a fake `go`, a fake module cache and a fake GOROOT.

setup() {
  T=$BATS_TEST_TMPDIR
  export FAKE_CACHE=$T/cache FAKE_GOROOT=$T/goroot FAKE_VERSION_M=$T/version-m
  mkdir -p "$T/bin" "$FAKE_GOROOT" "$FAKE_CACHE/github.com/!foo/bar@v1.0.0" "$FAKE_CACHE/example.com/app@v0.8.0"
  echo 'Go license text' > "$FAKE_GOROOT/LICENSE"
  echo 'bar license text' > "$FAKE_CACHE/github.com/!foo/bar@v1.0.0/LICENSE"
  echo 'bar notice text' > "$FAKE_CACHE/github.com/!foo/bar@v1.0.0/NOTICE"
  echo 'app license text' > "$FAKE_CACHE/example.com/app@v0.8.0/LICENSE.md"
  cat > "$T/bin/go" <<'S'
#!/usr/bin/env bash
case "$1 $2" in
  "version -m") cat "$FAKE_VERSION_M" ;;
  "env GOMODCACHE") echo "$FAKE_CACHE" ;;
  "env GOROOT") echo "$FAKE_GOROOT" ;;
  *) echo "fake go: unsupported $*" >&2; exit 2 ;;
esac
S
  chmod +x "$T/bin/go"
  export PATH=$T/bin:$PATH
}

# version_m <main module version>: `go version -m` output for a binary with one dependency
version_m() {
  printf '%s\n' "/x/bin: go1.27.4" \
    $'\tpath\texample.com/app/cmd/app' \
    $'\tmod\texample.com/app\t'"$1"$'\th1:abc=' \
    $'\tdep\tgithub.com/Foo/bar\tv1.0.0\th1:def=' \
    $'\tbuild\tGOOS=darwin' > "$FAKE_VERSION_M"
}

@test "notices carry Go's license, the main module and every dependency with its NOTICE" {
  version_m v0.8.0
  run helper/notices.sh /x/bin "$T/out.txt"
  [ "$status" -eq 0 ]
  grep -qx '==== Go standard library and runtime go1.27.4 ====' "$T/out.txt"
  grep -qx 'Go license text' "$T/out.txt"
  grep -qx '==== example.com/app v0.8.0 ====' "$T/out.txt"
  grep -qx 'app license text' "$T/out.txt"
  grep -qx '==== github.com/Foo/bar v1.0.0 ====' "$T/out.txt"
  grep -qx 'bar license text' "$T/out.txt"
  grep -qx 'bar notice text' "$T/out.txt"
}

@test "a main module built from this repo (devel) is left out" {
  version_m '(devel)'
  run helper/notices.sh /x/bin "$T/out.txt"
  [ "$status" -eq 0 ]
  ! grep -q 'example.com/app' "$T/out.txt"
  grep -qx '==== github.com/Foo/bar v1.0.0 ====' "$T/out.txt"
}

@test "a module without a license file fails the build" {
  version_m v0.8.0
  rm "$FAKE_CACHE/example.com/app@v0.8.0/LICENSE.md"
  run helper/notices.sh /x/bin "$T/out.txt"
  [ "$status" -ne 0 ]
  [[ $output == *"no license file for example.com/app@v0.8.0"* ]] || false
}

@test "Go's license is found where Homebrew puts it, beside GOROOT" {
  version_m v0.8.0
  mkdir "$FAKE_GOROOT/libexec"
  export FAKE_GOROOT=$FAKE_GOROOT/libexec
  run helper/notices.sh /x/bin "$T/out.txt"
  [ "$status" -eq 0 ]
  grep -qx 'Go license text' "$T/out.txt"
}

@test "no Go license anywhere fails the build" {
  version_m v0.8.0
  rm "$FAKE_GOROOT/LICENSE"
  run helper/notices.sh /x/bin "$T/out.txt"
  [ "$status" -ne 0 ]
  [[ $output == *"no Go LICENSE"* ]] || false
}

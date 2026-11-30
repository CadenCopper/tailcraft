#!/usr/bin/env bats
# Release scripts against a fake gh (ci/fake-gh.bash).

load fake-gh

setup() {
  fake_gh_setup
  CI_YML=$BATS_TEST_TMPDIR/ci.yml
  cat > "$CI_YML" <<'Y'
jobs:
  boot:
    strategy:
      matrix:
        include:
          - { os: ubuntu-latest, paper: "1.21.8", java: 21, flags: "" }
          - { os: ubuntu-latest, paper: "26.3", java: 25, flags: "" }
          - { os: ubuntu-latest, paper: "latest", java: 25, flags: "" }
          - { os: macos-latest, paper: "1.21.8", java: 21, flags: "--expect-unsupported" }
Y
}

@test "notes list every boot version with its Java" {
  run ci/release-notes.sh "$CI_YML"
  [ "$status" -eq 0 ]
  [[ $output == *"## Tested on"* ]] || false
  [[ $output == *"| Paper 1.21.8 | Java 21 |"* ]] || false
  [[ $output == *"| Paper 26.3 | Java 25 |"* ]] || false
  [[ $output == *"the newest stable Paper at release time | Java 25 |"* ]] || false
  [[ $output == *"checked on macOS"* ]] || false
  [[ $output == *"govulncheck"* && $output == *"gitleaks"* ]] || false
  [[ $output != *"Paper latest"* ]] || false
}

@test "notes keep the changelog and replace an old Tested on section" {
  printf '# Changelog\n\n* fix a thing\n\n## Tested on\n\nold row\n' > "$BATS_TEST_TMPDIR/body"
  run ci/release-notes.sh "$CI_YML" "$BATS_TEST_TMPDIR/body"
  [ "$status" -eq 0 ]
  [[ $output == "# Changelog"* ]] || false
  [[ $output == *"* fix a thing"* ]] || false
  [[ $output != *"old row"* ]] || false
  [ "$(grep -c '^## Tested on' <<<"$output")" -eq 1 ]
}

@test "notes fail without boot entries" {
  echo 'jobs: {}' > "$CI_YML"
  run ci/release-notes.sh "$CI_YML"
  [ "$status" -ne 0 ]
  [[ $output == *"no boot"* ]] || false
}

@test "mark-replaced prepends once" {
  make_release v1.0.0 "old notes"
  make_release v1.0.1 "new notes"
  run ci/mark-replaced.sh o/r v1.0.1
  [ "$status" -eq 0 ]
  run ci/mark-replaced.sh o/r v1.0.1
  [ "$status" -eq 0 ]
  body=$(cat "$GH_STATE/v1.0.0/body.md")
  [[ $body == "> Replaced by [v1.0.1](https://github.com/o/r/releases/tag/v1.0.1). Please update."* ]] || false
  [ "$(grep -c 'Replaced by' <<<"$body")" -eq 1 ]
  [[ $body == *"old notes"* ]] || false
  [ "$(cat "$GH_STATE/v1.0.1/body.md")" = "new notes" ]
}

@test "mark-replaced skips drafts when finding the previous release" {
  make_release v1.0.0 "old notes"
  make_release v1.0.1 "draft notes" draft
  make_release v1.0.2 "new notes"
  run ci/mark-replaced.sh o/r v1.0.2
  [ "$status" -eq 0 ]
  [[ $(cat "$GH_STATE/v1.0.0/body.md") == "> Replaced by [v1.0.2]"* ]] || false
  [ "$(cat "$GH_STATE/v1.0.1/body.md")" = "draft notes" ]
}

@test "mark-replaced leaves a withdrawn release alone" {
  make_release v1.0.0 "> **Withdrawn:** bad. Use [v1.0.1](u) instead."
  make_release v1.0.1 "new"
  run ci/mark-replaced.sh o/r v1.0.1
  [ "$status" -eq 0 ]
  [ "$(writes)" -eq 0 ]
}

@test "mark-replaced with no earlier release is a no-op" {
  make_release v1.0.0 "first"
  run ci/mark-replaced.sh o/r v1.0.0
  [ "$status" -eq 0 ]
  [[ $output == *"no earlier release"* ]] || false
  [ "$(writes)" -eq 0 ]
}

withdraw_fixture() {
  make_release v1.0.0 "# 1.0.0 notes"
  asset v1.0.0 TailCraft-1.0.0.jar "jar"
  asset v1.0.0 join.ps1 "old-ps1"
  asset v1.0.0 join.sh "old-sh"
  asset v1.0.0 tailcat-darwin-arm64 "tc"
  asset v1.0.0 SHA256SUMS "stale"
  make_release v1.0.1 "# 1.0.1 notes"
  asset v1.0.1 join.ps1 "new-ps1"
  asset v1.0.1 join.sh "new-sh"
}

sums() { (cd "$GH_STATE/v1.0.0" && for f in join.ps1 join.sh tailcat-darwin-arm64; do shasum -a 256 "$f"; done); }

@test "withdraw removes the jar, swaps the scripts and rewrites SHA256SUMS" {
  withdraw_fixture
  run ci/withdraw.sh o/r v1.0.0 v1.0.1 "bad gate"
  [ "$status" -eq 0 ]
  [ ! -e "$GH_STATE/v1.0.0/TailCraft-1.0.0.jar" ]
  [ "$(cat "$GH_STATE/v1.0.0/join.ps1")" = new-ps1 ]
  [ "$(cat "$GH_STATE/v1.0.0/join.sh")" = new-sh ]
  [ "$(cat "$GH_STATE/v1.0.0/SHA256SUMS")" = "$(sums)" ]
  body=$(cat "$GH_STATE/v1.0.0/body.md")
  [[ $body == "> **Withdrawn:** bad gate. Use [v1.0.1](https://github.com/o/r/releases/tag/v1.0.1) instead."* ]] || false
  [[ $body == *"# 1.0.0 notes"* ]] || false
  [ "$(cat "$GH_STATE/v1.0.1/join.ps1")" = new-ps1 ]
}

@test "withdraw twice changes nothing more" {
  withdraw_fixture
  ci/withdraw.sh o/r v1.0.0 v1.0.1 "bad gate"
  first=$(cat "$GH_STATE/v1.0.0/SHA256SUMS")
  run ci/withdraw.sh o/r v1.0.0 v1.0.1 "bad gate"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'Withdrawn' "$GH_STATE/v1.0.0/body.md")" -eq 1 ]
  [ "$(cat "$GH_STATE/v1.0.0/SHA256SUMS")" = "$first" ]
}

@test "withdraw refuses a bad replacement before any change" {
  withdraw_fixture
  make_release v1.0.2 "draft" draft
  make_release v1.0.3 "> **Withdrawn:** also bad. Use [v1.0.4](u) instead."
  for args in "v1.0.1 v1.0.0" "v1.0.0 v1.0.0" "v1.0.0 v9.9.9" "v1.0.0 v1.0.2" "v1.0.0 v1.0.3" "v1.0.0 1.0.1" "v9.0.0 v9.9.9"; do
    # shellcheck disable=SC2086
    run ci/withdraw.sh o/r $args "reason"
    [ "$status" -ne 0 ] || { echo "accepted: $args"; false; }
  done
  [ "$(writes)" -eq 0 ]
  [ -e "$GH_STATE/v1.0.0/TailCraft-1.0.0.jar" ]
}

@test "withdraw refuses a multi-line, empty or 201-character reason" {
  withdraw_fixture
  for reason in "$(printf 'line one\nline two')" "" "$(printf 'x%.0s' $(seq 201))"; do
    run ci/withdraw.sh o/r v1.0.0 v1.0.1 "$reason"
    [ "$status" -ne 0 ]
  done
  [ "$(writes)" -eq 0 ]
}

@test "a reason with \$(...) and backticks is written as text, never run" {
  withdraw_fixture
  cd "$BATS_TEST_TMPDIR"
  run "$BATS_TEST_DIRNAME/withdraw.sh" o/r v1.0.0 v1.0.1 'gate $(touch pwned) `touch pwned2`'
  [ "$status" -eq 0 ]
  [ ! -e pwned ] && [ ! -e pwned2 ]
  grep -qF 'gate $(touch pwned) `touch pwned2`. Use' "$GH_STATE/v1.0.0/body.md"
}

@test "withdraw changes nothing when the fixed release has no friend scripts" {
  withdraw_fixture
  rm "$GH_STATE/v1.0.1/join.ps1" "$GH_STATE/v1.0.1/join.sh"
  asset v1.0.1 TailCraft-1.0.1.jar "jar"
  run ci/withdraw.sh o/r v1.0.0 v1.0.1 "bad gate"
  [ "$status" -ne 0 ]
  [ "$(writes)" -eq 0 ]
  [ -e "$GH_STATE/v1.0.0/TailCraft-1.0.0.jar" ]
}

@test "withdrawing again with a newer fix points the notes at the newer fix" {
  withdraw_fixture
  ci/withdraw.sh o/r v1.0.0 v1.0.1 "bad gate"
  make_release v1.0.2 "# 1.0.2 notes"
  asset v1.0.2 join.ps1 "newer-ps1"
  asset v1.0.2 join.sh "newer-sh"
  run ci/withdraw.sh o/r v1.0.0 v1.0.2 "bad gate"
  [ "$status" -eq 0 ]
  body=$(cat "$GH_STATE/v1.0.0/body.md")
  [[ $body == "> **Withdrawn:** bad gate. Use [v1.0.2](https://github.com/o/r/releases/tag/v1.0.2) instead."* ]] || false
  [ "$(grep -c 'Withdrawn' <<<"$body")" -eq 1 ]
  [[ $body == *"# 1.0.0 notes"* ]] || false
  [ "$(cat "$GH_STATE/v1.0.0/join.ps1")" = newer-ps1 ]
}

@test "withdraw drops a trailing period and refuses < in the reason" {
  withdraw_fixture
  run ci/withdraw.sh o/r v1.0.0 v1.0.1 "an <!-- comment"
  [ "$status" -ne 0 ]
  [ "$(writes)" -eq 0 ]
  run ci/withdraw.sh o/r v1.0.0 v1.0.1 "bad gate."
  [ "$status" -eq 0 ]
  [[ $(cat "$GH_STATE/v1.0.0/body.md") == "> **Withdrawn:** bad gate. Use ["* ]] || false
}

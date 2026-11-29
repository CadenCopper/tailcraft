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
  [[ $output == *"## Tested on"* ]]
  [[ $output == *"| Paper 1.21.8 | Java 21 |"* ]]
  [[ $output == *"| Paper 26.3 | Java 25 |"* ]]
  [[ $output == *"the newest stable Paper at release time | Java 25 |"* ]]
  [[ $output == *"checked on macOS"* ]]
  [[ $output == *"govulncheck"* && $output == *"gitleaks"* ]]
  [[ $output != *"Paper latest"* ]]
}

@test "notes keep the changelog and replace an old Tested on section" {
  printf '# Changelog\n\n* fix a thing\n\n## Tested on\n\nold row\n' > "$BATS_TEST_TMPDIR/body"
  run ci/release-notes.sh "$CI_YML" "$BATS_TEST_TMPDIR/body"
  [ "$status" -eq 0 ]
  [[ $output == "# Changelog"* ]]
  [[ $output == *"* fix a thing"* ]]
  [[ $output != *"old row"* ]]
  [ "$(grep -c '^## Tested on' <<<"$output")" -eq 1 ]
}

@test "notes fail without boot entries" {
  echo 'jobs: {}' > "$CI_YML"
  run ci/release-notes.sh "$CI_YML"
  [ "$status" -ne 0 ]
  [[ $output == *"no boot"* ]]
}

@test "mark-replaced prepends once" {
  make_release v1.0.0 "old notes"
  make_release v1.0.1 "new notes"
  run ci/mark-replaced.sh o/r v1.0.1
  [ "$status" -eq 0 ]
  run ci/mark-replaced.sh o/r v1.0.1
  [ "$status" -eq 0 ]
  body=$(cat "$GH_STATE/v1.0.0/body.md")
  [[ $body == "> Replaced by [v1.0.1](https://github.com/o/r/releases/tag/v1.0.1). Please update."* ]]
  [ "$(grep -c 'Replaced by' <<<"$body")" -eq 1 ]
  [[ $body == *"old notes"* ]]
  [ "$(cat "$GH_STATE/v1.0.1/body.md")" = "new notes" ]
}

@test "mark-replaced skips drafts when finding the previous release" {
  make_release v1.0.0 "old notes"
  make_release v1.0.1 "draft notes" draft
  make_release v1.0.2 "new notes"
  run ci/mark-replaced.sh o/r v1.0.2
  [ "$status" -eq 0 ]
  [[ $(cat "$GH_STATE/v1.0.0/body.md") == "> Replaced by [v1.0.2]"* ]]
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
  [[ $output == *"no earlier release"* ]]
  [ "$(writes)" -eq 0 ]
}

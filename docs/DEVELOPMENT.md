# TailCraft development and operations

How to build, test and run TailCraft, plus notes for operating it. Installing is in [INSTALL.md](../INSTALL.md).

## Toolchain (macOS dev)

- Go 1.27.4 (`brew install go`); helper module `github.com/CadenCopper/tailcraft/helper`
- tailcat pinned in `helper/go.mod`: `v0.8.0`. The friend scripts install the tailcat v0.8.0 client too (`$TailcatVersion` in join.ps1, `TC_TAILCAT_VERSION` in join.sh, and the macOS build in release.yml); bump them together. Stock Go builds it; no toolchain directive. Its `build-tags.txt` lists optional `ts_omit_*` tags for smaller binaries.
- Java 21: `export JAVA_HOME=/opt/homebrew/opt/openjdk@21`; Gradle 9.9.1; plugin is in `plugin/`
- PowerShell 7.7.0 (`brew install powershell`; there is no cask of that name)

## Build

```
# helper: Go tests; plugin: builds the helper too, then the jar with LICENSE and THIRD_PARTY_NOTICES in META-INF
cd helper && go vet ./... && go test ./...
cd plugin && JAVA_HOME=/opt/homebrew/opt/openjdk@21 ./gradlew build   # plugin/build/libs/TailCraft-0.1.0.jar
```

## Friend installer

`join/join.ps1` and `join/join.sh` ship as assets of each GitHub release (the release workflow fills in `@VERSION@` in join.sh). By default `/tailcraft invite` links to the scripts of the plugin's own release, so a friend always gets the script that matches the server's version. `join-script-url-windows` and `join-script-url-unix` in config.yml override that.
The logon task runs `%LOCALAPPDATA%\TailCraft\watchdog.ps1` (written by join.ps1). It pings Minecraft through the tunnel every 30 s and restarts `tailcat forward` after 2 failed pings, because a running forward never reconnects after a server restart.
Tests: `pwsh -c "Invoke-Pester join/join.Tests.ps1"`

`join/join.sh` is the Linux and macOS installer: `curl -fsSL '<url>' | bash -s -- '<address>'`. It installs into `~/.local/share/tailcraft` (Linux, a systemd user service `tailcraft.service`) or `~/Library/Application Support/TailCraft` (macOS, LaunchAgent `dev.cadencopper.tailcraft`) and runs the same watchdog as Windows (`watchdog.sh`). Linux gets tailcat v0.8.0 from tailcat's own release; macOS gets it from our public release (`TAILCRAFT_VERSION`, filled in by the release workflow) and refuses to install until one exists.
Tests: `bats join/join.bats` and `shellcheck -s bash join/join.sh` (`brew install bats-core shellcheck`; needs `python3`). bats runs on macOS `/bin/bash` 3.2, which is the oldest bash the script must support. `join/fixtures/slp-reply.bin` is a real status reply from dev with 0 players online (no names or UUIDs).

## Tests

All four suites, from the repo root:

```
(cd helper && go vet ./... && go test ./...)            # Go helper
(cd plugin && ./gradlew test)                           # plugin (JUnit); also builds the helper
pwsh -c "Invoke-Pester join/join.Tests.ps1"             # Windows friend script (Pester)
bats join/join.bats deploy/*.bats && shellcheck -s bash join/join.sh deploy/*.sh   # Linux/macOS friend script and deploy scripts
```

## CI

`.github/workflows/ci.yml` runs on every push and pull request: Go (`vet`, `test -race`), the Gradle build, Pester under Windows PowerShell 5.1 and `pwsh`, bats and shellcheck on Linux and macOS, and a real Paper boot test. `ci/boot-test.sh [--expect-unsupported] <paper-version> <jar>` downloads Paper, loads the jar and waits for `[TailCraft] Helper ready`. CI runs it on Paper 1.21.8 (Java 21) and 26.3 (Java 25). On macOS the helper is not supported, so there `--expect-unsupported` checks the plugin refuses it cleanly and stays enabled. It needs no secrets.

## Private-repo limits

While `CadenCopper/tailcraft` is private, GitHub serves its release assets only to signed-in collaborators. So until it is public:

- CI, release PRs, GitHub Releases and `install-server.sh --release` (with a `gh` login) work.
- Friend invites don't: they download `join.ps1` or `join.sh` from the release. Set `join-script-url-windows` and `join-script-url-unix` to another https copy to test before then.
- Mac friends can't install: they also need the macOS tailcat binaries from the release.
- The update checker finds nothing: the GitHub API returns 404.
- Build attestations and private vulnerability reporting are unavailable.

## Operations

Paths are relative to the server directory. Stop the server before editing any file below.

**Server identity.** `plugins/TailCraft/state/server-state.json` is the server's key and address. Back it up with the world. If it is lost or regenerated, the address changes and every friend must re-run the installer with a new invite.

**Re-picking the region.** With the server stopped, delete the `RegionID` field from `server-state.json`; the helper picks the nearest region on the next start and pins it again. There is no `region:` config key.

**Rotating the address.** Move `state/` aside, start the server (a new identity is created), then send every friend a new `/tailcraft invite`.

**Recovery.**
- Corrupt `keys.yml`: the plugin disables itself and the helper does not start. Restore it from a backup or fix the YAML.
- A non-empty `keys.yml` with no `friends:` section loads as EMPTY, and the next `/tailcraft add` or `remove` saves that, un-approving everyone. Check `/tailcraft list` before changing anything after a hand edit.
- Corrupt `server-state.json`: the helper stops with an error (see the server log). Restore it from a backup; regenerating it is the same as rotating the address.

**Updating the friend scripts.** Commit the change in `join/`. The next release ships it, and servers on that version link to it.

**Friend uninstall** (PowerShell): `irm '<join-script-url-windows>' | iex; Join-TailCraft -Uninstall` (add `-RemoveKey` to delete their key too). Linux and macOS: `curl -fsSL '<join.sh url>' | bash -s -- --uninstall` (add `--remove-key`).

**Expected behaviour.**
- After any server or helper restart, friends reconnect on their own in about 20–90 s (the watchdog).
- Connection throttle: every tunnel arrives from 127.0.0.1, which Paper exempts; no change needed.
- Windows (tested 2026-11-17 on Windows, phone hotspot): no SmartScreen or Defender prompt on install. Windows Security asks to allow `tailcat.exe` on first run; either answer works (declining or Esc means relay only, no direct path). No console window at logon.
- `Stop-ScheduledTask TailCraft` stops the watchdog but leaves `tailcat.exe` running, so the tunnel stays up. To really stop it, use `Join-TailCraft -Uninstall` or `Stop-Process -Name tailcat`. `Start-ScheduledTask TailCraft` clears the leftover on its own (the watchdog kills old forwards when it starts).

**Known gaps.**
- Invites carry the short address, so each friend's forward fetches the DERP map from tailcat.dev when it starts.
- `/tailcraft remove` un-whitelists the player even if they were whitelisted before the plugin added them. Re-add with `/whitelist add <name>`.
- `dns-name` and its TXT record (short address) are untested. Leave `dns-name` empty until they are.
- Gradle builds the helper and runs `helper/notices.sh`, which fails the build if a bundled Go module has no license file. So `go` (1.27.4 or newer) must be on the Gradle daemon's PATH, with `JAVA_HOME=/opt/homebrew/opt/openjdk@21`.


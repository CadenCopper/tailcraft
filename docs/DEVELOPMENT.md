# TailCraft development and operations

How to build, test and run TailCraft, plus notes for operating it. Installing is in [INSTALL.md](../INSTALL.md).

## Toolchain (macOS dev)

- Go 1.27.5 (`brew install go`); helper module `github.com/CadenCopper/tailcraft/helper`
- tailcat pinned in `helper/go.mod`: `v0.8.0`. The friend scripts install the tailcat v0.8.0 client too (`$TailcatVersion` in join.ps1, `TC_TAILCAT_VERSION` in join.sh, and the macOS build in release.yml); bump them together. Stock Go builds it; no toolchain directive. Its `build-tags.txt` lists optional `ts_omit_*` tags for smaller binaries.
- Java 21 (`brew install openjdk@21`): `export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home`. Gradle needs the JDK home inside the keg, not `/opt/homebrew/opt/openjdk@21` itself. Gradle 9.9.1; plugin is in `plugin/`
- PowerShell 7.7.0 (`brew install powershell`; there is no cask of that name)

## Build

```
# helper: Go tests; plugin: builds the helper too, then the jar with LICENSE and THIRD_PARTY_NOTICES in META-INF
cd helper && go vet ./... && go test ./...
cd plugin && ./gradlew -Porg.gradle.java.installations.paths="$JAVA_HOME" build   # plugin/build/libs/TailCraft-<version>.jar
```

## Friend installer

`join/join.ps1` and `join/join.sh` ship as assets of each GitHub release (the release workflow fills in `@VERSION@` in join.sh). By default `/tailcraft invite` links to the scripts of the plugin's own release, so a friend always gets the script that matches the server's version. `join-script-url-windows` and `join-script-url-unix` in config.yml override that.
The logon task runs `%LOCALAPPDATA%\TailCraft\watchdog.ps1` (written by join.ps1). It pings Minecraft through the tunnel every 30 s and restarts `tailcat forward` after 2 failed pings, because a running forward never reconnects after a server restart.
Tests: `pwsh -c "Invoke-Pester join/join.Tests.ps1"`

**tailcat CLI facts** both scripts rely on (checked against tailcat v0.8.0):

- `tailcat genkey --list` prints one saved key NAME per line (no extension, no header);
  nothing is printed when there are none.
- `tailcat genkey --client --key=client-default` writes <config>/tailcat/keys/client-default.private.json,
  prints "# wrote file to <path>" then a line `nodekey:<64 hex>` (the public key). If the key
  exists it refuses (exit 1) unless --force; we never pass --force.
- `tailcat printpub` prints `nodekey:<64 hex>` for client-default. With no client-default it prints
  a throwaway ephemeral key instead, so we only call it after `genkey --list` shows client-default.
- Client modes (incl. `forward` and `printpub`) load "client-default" automatically, so we pass no --key.
  (--key is a global flag: `tailcat --key=<file> <subcommand>`.)
- <config> is os.UserConfigDir: %AppData% on Windows, so keys live in %AppData%\tailcat\keys.
- <address> is a tailcat short address (tc...) or a DNS name with a tailcat= TXT record.
- A forward meows to the server once per process; after a server restart the server forgets it and
  the old process never recovers. So the logon task runs watchdog.ps1, which restarts the forward
  when a Minecraft status ping through it stops answering.

`join/join.sh` is the Linux and macOS installer: `curl -fsSL '<url>' | bash -s -- '<address>'`. It installs into `~/.local/share/tailcraft` (Linux, a systemd user service `tailcraft.service`) or `~/Library/Application Support/TailCraft` (macOS, LaunchAgent `dev.cadencopper.tailcraft`) and runs the same watchdog as Windows (`watchdog.sh`). Linux gets tailcat v0.8.0 from tailcat's own release; macOS gets it from our public release (`TAILCRAFT_VERSION`, filled in by the release workflow) and refuses to install until one exists.
Tests: `bats join/join.bats` and `shellcheck -s bash join/join.sh` (`brew install bats-core shellcheck`; needs `python3`). bats runs on macOS `/bin/bash` 3.2, which is the oldest bash the script must support. `join/fixtures/slp-reply.bin` is a real status reply from a test server with 0 players online (no names or UUIDs).

## Tests

All the suites and the scans, from the repo root:

```
(cd helper && go vet ./... && go test ./...)            # Go helper
(cd plugin && ./gradlew test)                           # plugin (JUnit); also builds the helper
pwsh -c "Invoke-Pester join/join.Tests.ps1"             # Windows friend script (Pester)
bats join/join.bats deploy/*.bats ci/release.bats helper/notices.bats && shellcheck -s bash join/join.sh deploy/*.sh ci/*.sh helper/*.sh   # friend, deploy, release and notices scripts
ci/scan.sh source                                       # gitleaks and govulncheck (brew install gitleaks)
```

## CI

`.github/workflows/ci.yml` runs on every push and pull request, and every Monday so a new Paper build that breaks TailCraft shows up without a code change. It runs Go (`vet`, `test -race`), `ci/scan.sh source` (gitleaks and govulncheck), the Gradle build, Pester under Windows PowerShell 5.1 and `pwsh`, bats (including `ci/release.bats`, which tests the release scripts against a fake `gh`) and shellcheck on Linux and macOS, and a real Paper boot test. It needs no secrets.

**Boot test.** `ci/boot-test.sh [--expect-unsupported] <paper-version|latest> <jar>` downloads that version's newest Paper build, checks its SHA-256, and starts it with the jar. It waits for `[TailCraft] Helper ready`, then runs `status`, `invite`, `add Notch <key>` (a real Mojang lookup), `list`, `remove Notch`, `help` and `reload` from the console. It fails if any of them doesn't answer or Paper logs an error. CI runs it on every stable Paper release from 1.21.8 to 26.4.1 and on `latest`, the newest stable release. On macOS the helper is not supported, so there `--expect-unsupported` checks the plugin refuses it cleanly, stays enabled and still answers its commands.

Older 1.21 releases (1.21.1, 1.21.4 and 1.21.7) also booted and answered every command in a local macOS run, but they are not tested in CI, so the documented floor stays 1.21.8, the version the plugin compiles against. Adding a Paper release is one line in the `boot` matrix.

**Coverage.** Each run's summary page shows it, and CI fails if it drops below a floor set just under today's level:

| Part | Measured by | Floor |
|---|---|---|
| Helper (Go) | `go test -coverprofile` | 62% of statements |
| Plugin (Java) | JaCoCo; the floor is in `plugin/build.gradle.kts`, so `./gradlew build` checks it locally | 34% of lines |
| `join.ps1` | Pester code coverage, on PowerShell 7 | 79% of commands |

The plugin's number is low because `TailCraftCommand`, `TailCraftPlugin` and `HelperProcess` only run inside a real server; the boot test covers them instead. Most of the logic they call is at or near 100% (keys, invites, completions, updates); `Messages` (67%) and `ConfigMigrator` (38%) are the gaps worth filling first. `join.sh` has no coverage number: bats can't measure it, and its 31 tests matter more. Raise a floor when you add tests.

## Before the repo was public

`CadenCopper/tailcraft` was private until 2026-12-11. What that left behind:

- Releases up to v1.0.2 were published while it was private, so they have no build attestations. Later releases get them; the release workflow skips that step only while a repository is private.
- 0.x servers used gist copies of the friend scripts, set in `join-script-url-windows` and `join-script-url-unix`, because private release assets need a GitHub login. An upgraded server keeps those values until they are cleared (see [INSTALL.md](../INSTALL.md#upgrading)), and the plugin warns about them at start and on reload.

## Releasing

**The release path.** Merging changes into main keeps a release-please PR up to date. Merging that PR is the decision to release. `.github/workflows/release.yml` then:

1. creates the tag and a draft release with the changelog;
2. runs the whole CI matrix on the tag;
3. builds the jar, the friend scripts and the macOS tailcat, and writes `SHA256SUMS`;
4. scans (`ci/scan.sh`):
   - gitleaks on the source;
   - govulncheck on the helper source, both helper binaries and both macOS tailcat binaries.
   A finding stops the release before anything is uploaded;
5. uploads the files and, once the repo is public, their build attestations;
6. adds a **Tested on** section to the notes (`ci/release-notes.sh`). It lists every Paper and Java version in CI's `boot` matrix, the server and friend platforms, and the scans. It's read from the matrix the release just passed, so it can't claim more than was tested;
7. publishes the release through the `release` environment, so it shows in the repo's **Deployments** section (newest active, older ones greyed out);
8. adds "Replaced by vX. Please update." to the top of the previous release (`ci/mark-replaced.sh`).

A scan finding stops every release, including the fix you need before withdrawing a release. A finding in Go's standard library is fixed by raising the `go` line in `helper/go.mod` to the patched Go release; one in a module, by updating it (Dependabot usually opens that PR).

Old releases are never deleted: every server's invite links to its own version's release, so deleting one would break invites on servers still running it.

**Dry run.** Actions → Release → Run workflow, with a branch, tag or commit. It runs steps 2–4 and shows the files and the Tested on section on the run's summary page. It publishes nothing and creates no deployment. The dry run is named after the version in `plugin/gradle.properties`.

**Withdrawing a release** with a security problem. First publish the fixed release. Then go to Actions → Withdraw a release → Run workflow, with the version, the fixed version and a one-line reason. `ci/withdraw.sh` then:

- deletes the withdrawn release's jar;
- swaps its `join.ps1` and `join.sh` for the fixed release's, so old invites install the fixed friend setup and uninstalling keeps working;
- rewrites its `SHA256SUMS`. The new `SHA256SUMS` has no attestation, but the swapped scripts keep the fixed release's;
- adds "Withdrawn: <reason>. Use vY instead." to the top of its notes.

It checks everything, and downloads what it needs, before changing anything. Running it again changes nothing more, and running it with a newer fixed version points the notes at that one. Check that the run finished (green in the Actions tab); if it failed part way, run it again. Servers still on the withdrawn version keep working; their owners see the usual update notice.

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

**Code signing (not done; nothing bought).** What signing would and wouldn't change, checked 2026-11-29:
- The invite line (`irm ... | iex`) and the read-first path in docs/FRIENDS.md (`Get-Content -Raw ... | iex`) run script *text*. PowerShell checks no signature for text, so signing `join.ps1` changes nothing for either. It would only matter for someone running a saved `join.ps1` as a file under an `AllSigned` or `RemoteSigned` policy.
- `tailcat.exe` is Tailscale's binary, downloaded from their release and checked by hash. Signing it isn't ours to do. The 2026-11-17 Windows test showed no SmartScreen or Defender prompt.
- Windows signing, if wanted: Microsoft's Artifact Signing (formerly Trusted Signing) accepts individual developers in the US or Canada, on a paid pay-as-you-go Azure subscription. Basic includes 5,000 signatures a month. Microsoft's pricing page showed no price when checked, so see the Azure pricing calculator. Classic code-signing certificates from a CA cost more and need a hardware token.
- macOS: signing and notarizing `tailcat-darwin-*` needs the Apple Developer Program, $99 a year for an individual. A file `curl` downloads gets no quarantine flag, so Gatekeeper doesn't stop it today. The first Mac friend install, from the public v1.0.2 release on 2026-12-11, worked end to end.

**Known gaps.**
- Invites carry the short address, so each friend's forward fetches the DERP map from tailcat.dev when it starts.
- `/tailcraft remove` un-whitelists the player even if they were whitelisted before the plugin added them. Re-add with `/whitelist add <name>`.
- `dns-name` and its TXT record (short address) are untested. Leave `dns-name` empty until they are.
- Gradle builds the helper and runs `helper/notices.sh`, which fails the build if a bundled Go module has no license file. So `go` (1.27.5 or newer) must be on the Gradle daemon's PATH, with `JAVA_HOME` set as in [Toolchain](#toolchain-macos-dev).


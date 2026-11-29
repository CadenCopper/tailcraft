# Contributing to TailCraft

Thanks for helping. Bug reports and feature ideas go in the issue forms. For security problems, see [SECURITY.md](SECURITY.md) and don't open an issue.

## Build and test

You need Go 1.27.4 or newer, Java 21, PowerShell 7 with Pester, bats-core and shellcheck. [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) has the toolchain details.

Build the plugin jar (it builds the helper too): `cd plugin && ./gradlew build`. The jar is in `plugin/build/libs/`.

Run all four test suites before you open a pull request:

```
(cd helper && go vet ./... && go test ./...)            # Go helper
(cd plugin && ./gradlew test)                           # Paper plugin (JUnit)
pwsh -c "Invoke-Pester join/join.Tests.ps1"             # Windows friend script (Pester)
bats join/join.bats deploy/*.bats && shellcheck -s bash join/join.sh deploy/*.sh   # Linux/macOS friend script and deploy scripts
```

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/). Releases are made by release-please, which reads the commit subjects to pick the next version and write the changelog, so a subject that doesn't follow the format is left out of both.

- `feat: invites for Windows and macOS/Linux` (a new feature; bumps the minor version)
- `fix: reload keeps old state on any failure` (a bug fix; bumps the patch version)
- `fix(join): remove the old install only after the new one works` (a scope in brackets is optional)
- `docs: explain the private-repo limits`
- `ci: run bats on macOS`
- `chore: bump tailcat`
- `feat!: drop Paper 1.20` (a `!`, or a `BREAKING CHANGE:` footer, marks a breaking change)

Don't add co-author or AI attribution trailers (`Co-Authored-By:`, "Generated with …" and the like). A DCO sign-off isn't required.

## Pull requests

Keep a pull request to one change, and say how you tested it. Never commit server addresses, node keys, player names or UUIDs, local IPs, or personal paths. These behaviours must not change: unknown keys get no reply, revoking kicks at once, whitelisting is by name, and one key can't belong to two friends.

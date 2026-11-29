## What and why

<!-- What this changes and why. Link the issue if there is one. -->

## Testing

- [ ] `cd helper && go vet ./... && go test ./...`
- [ ] `cd plugin && ./gradlew test`
- [ ] `pwsh -c "Invoke-Pester join/join.Tests.ps1"`
- [ ] `bats join/join.bats deploy/*.bats` and `shellcheck`

## Checklist

- [ ] Commit subjects follow Conventional Commits (`feat:`, `fix:`, `docs:` …); see [CONTRIBUTING.md](../CONTRIBUTING.md)
- [ ] No co-author or AI attribution trailers
- [ ] No server addresses, node keys, player names, UUIDs, local IPs or personal paths

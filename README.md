<p align="center"><img src="docs/assets/logo-512.png" width="256" height="256" alt="TailCraft logo: a grey-blue pixel-art cat sitting on a grass block"></p>

# TailCraft

[![CI](https://github.com/CadenCopper/tailcraft/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/CadenCopper/tailcraft/actions/workflows/ci.yml?query=branch%3Amain)
[![Paper 1.21.8 to 26.3](https://img.shields.io/badge/Paper-1.21.8%20to%2026.3-blue)](docs/DEVELOPMENT.md#ci)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

Let your friends join your Paper server **without opening a port on your router**.

TailCraft is a Paper plugin that gives your server a private, encrypted tunnel built on [tailcat](https://github.com/tailscale/tailcat), Tailscale's open-source WireGuard tool. Each friend runs one command once, sends you a key, and from then on joins `localhost` in Minecraft. Anyone whose key you haven't approved gets no reply at all.

**Install:** [INSTALL.md](INSTALL.md) has the steps for server owners and a ready-to-send message for friends.

**For friends:** [docs/FRIENDS.md](docs/FRIENDS.md) explains in plain words what the setup line does, what it creates, and how to read the script before you run it.

## How it works

```
 Friend's PC                                              Your server
 ┌───────────────────────┐      encrypted WireGuard       ┌──────────────────────────┐
 │ Minecraft → localhost │      (direct, or through       │ TailCraft helper         │
 │ :25565                │──── Tailscale's relays) ──────▶│ checks the friend's key  │
 │ tailcat forward       │                                │ → Paper (127.0.0.1)      │
 │ (starts at login)     │      no inbound port needed    │                          │
 └───────────────────────┘                                └──────────────────────────┘
```

1. The plugin starts a small bundled helper that gives the server a permanent tailcat address. Both sides connect outward, so the router needs no forwarded port.
2. A friend pastes the line from `/tailcraft invite` into PowerShell (Windows) or a terminal (Linux, and macOS once TailCraft has a public release). It explains each of its five steps as it goes: it installs tailcat, creates the friend's key, and sets up a background service that starts the tunnel at login (a hidden scheduled task on Windows, a systemd user service on Linux, a LaunchAgent on macOS).
3. You approve their key with `/tailcraft add <name> <key>`. That also whitelists their Minecraft account.
4. Paper sees every tunnel player as coming from `127.0.0.1`. The usual whitelist, bans and permissions all still apply.

## Features

- **No port forwarding.** Works behind home routers and carrier-grade NAT. Connections go direct when possible and through Tailscale's relays otherwise.
- **Unknown keys are ignored.** An unapproved key gets no answer, so your server looks like it isn't there. `/tailcraft status` counts the attempts.
- **Revoking is instant.** `/tailcraft remove` closes the friend's tunnel, kicks them and takes them off the whitelist.
- **One-command friend setup.** No accounts and no admin rights. Friends add the server as `localhost` once.
- **Survives restarts.** The server keeps its address. A friend's tunnel reconnects by itself within about 90 seconds after a server restart or a PC reboot.
- **Nothing to type twice.** The invite carries the address, so friends never copy it.

## Requirements

- **Server:** Paper 1.21.8 or newer: 1.21.8 to 1.21.11 with Java 21, or 26.x with Java 25. CI starts a real server on every stable Paper release in that range, and on the newest one each week. The jar bundles helpers for Linux x86_64 and Linux ARM64 (aarch64, such as a Raspberry Pi 4 or 5) and picks the right one at start.
- **Friends:** Minecraft Java Edition on Windows 10 or 11, or on Linux (x86_64, ARM64 or ARMv7, with a systemd user session). macOS friends (Intel or Apple silicon) can join after TailCraft's first public release.

On any other server platform (Windows, macOS, other CPUs) the plugin still loads and its commands work, but the helper doesn't start. `/tailcraft status` says why.

## Commands and permissions

Commands also work from the server console without the `/`. `/tailcraft help` and tab completion only show the commands you have permission for; in game, click a help line to put it in the chat box. A mistyped command answers with its correct usage.

| Command | What it does |
| ------- | ------------ |
| `/tailcraft help` | Lists the commands you may use (also `/tailcraft` on its own) |
| `/tailcraft invite` | Prints the one-line installers (Windows and macOS/Linux) to send a friend. In game, click it to copy |
| `/tailcraft add <name> <key>` | Approves a friend's key and whitelists their Minecraft account |
| `/tailcraft remove <name> [--force]` | Revokes the key, kicks the player and removes them from the whitelist. Removing yourself in game needs `--force` |
| `/tailcraft list` | Who is online and who is invited (names only) |
| `/tailcraft reload` | Re-reads config.yml, messages.yml (your overrides) and keys.yml; on any error the old settings stay |
| `/tailcraft status` | Version, helper uptime, relay region, server address, friend counts and rejected attempts |

| Permission | Allows | Default |
| ---------- | ------ | ------- |
| `tailcraft.invite` | `/tailcraft invite` | op |
| `tailcraft.add` | `/tailcraft add` | op |
| `tailcraft.remove` | `/tailcraft remove` | op |
| `tailcraft.list` | `/tailcraft list` | op |
| `tailcraft.status` | `/tailcraft status` | op |
| `tailcraft.reload` | `/tailcraft reload` | op |
| `tailcraft.notify` | Seeing the "new version available" notice when joining | op |
| `tailcraft.admin` | All of the above | op |

## Configuration

To change a message, copy its line from `plugins/TailCraft/messages-default.yml` (a reference, rewritten at every start; edits there are ignored) into `plugins/TailCraft/messages.yml`, which holds only your overrides.

`plugins/TailCraft/config.yml`. Run `/tailcraft reload` after changing it.

```yaml
config-version: 1    # schema version; TailCraft upgrades the file itself, do not edit
dns-name: ""         # optional DNS name for the server's address (untested; leave empty)
target: "127.0.0.1"  # where the helper reaches Paper; set to server-ip from server.properties if that is set
join-script-url-windows: ""  # Windows friend installer for /tailcraft invite; empty: the one in this version's release
join-script-url-unix: ""     # the macOS/Linux one; empty: the one in this version's release
update-check: true   # once a day, check GitHub for a newer release and tell ops (notify only, never downloads)
```

**Updates.** With `update-check` on, TailCraft checks the latest release of `CadenCopper/tailcraft` on GitHub at start and then daily. If there is a newer version, it logs one line and tells players with `tailcraft.notify` when they join. It only notifies: nothing is downloaded or installed. Set it to `false` to turn the check off.

**Reload.** `/tailcraft reload` re-reads `config.yml`, `messages.yml` and `keys.yml` and lists what changed. Friends removed from `keys.yml` by hand are disconnected and kicked. If any file has an error, the old settings stay in use.

Approved friends are stored in `plugins/TailCraft/keys.yml`. The server's identity is in `plugins/TailCraft/state/`. Back it up with your world: if it's lost, every friend has to run a new invite.

## Security and privacy

- **What connects where.**
  - The helper connects out to Tailscale's free tailcat relay servers and fetches the relay list from `tailcat.dev`.
  - Game traffic is end-to-end encrypted with WireGuard, so the relays can't read it.
  - `/tailcraft add` looks up the player's name with Mojang, through Paper.
  - Once a day the plugin asks `api.github.com` whether a newer release exists. It only tells you, never downloads or installs anything, and `update-check: false` turns it off.
  - The friend installer downloads a pinned tailcat release from GitHub and checks its SHA-256 hash.
- **No telemetry.** TailCraft sends no usage data anywhere.
- **Keys.** A friend's private key never leaves their PC; you only ever see the public key (`nodekey:…`). The server's private key is in `state/`.
- **The relays come with no guarantees.** Tailscale offers its public tailcat relays free and best-effort, rate-limited, with no uptime promise, and can withdraw them at any time.

## Limitations

- The whitelist is what ties a key to one Minecraft account. Keep it on (`/whitelist on`).
- `/tailcraft remove` also un-whitelists a player you had whitelisted before you added them with TailCraft.
- `/reload` is not supported. Restart the server instead.
- A Minecraft server on the friend's own PC would clash with the tunnel on port 25565.
- A friend's computer has one tunnel, always at `localhost:25565`, so it can join one TailCraft server at a time. Running a second server's invite switches the tunnel to that server. To go back, run the first server's invite again; the friend keeps the same key, so no new approval is needed.
- Removing TailCraft from a friend's computer: see [INSTALL.md](INSTALL.md#removing-tailcraft-from-a-friends-computer).

## Building from source

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md). In short, `cd plugin && ./gradlew build` with Go 1.27.5+ and Java 21 installed.

## License

TailCraft is MIT-licensed; see [LICENSE](LICENSE). The jar bundles a helper built with Go from tailcat (BSD-3-Clause) and other open-source Go modules. Their licenses are in the jar at `META-INF/THIRD_PARTY_NOTICES.txt`. Each release also carries tailcat built for macOS (`tailcat-darwin-*`), with its licenses in `tailcat-darwin-THIRD_PARTY_NOTICES.txt`.

TailCraft is not affiliated with or endorsed by Tailscale, PaperMC or Mojang.

# Installing TailCraft

TailCraft lets approved friends join your Paper server over an encrypted Tailcat tunnel, so you don't need a router port forward. The server owner installs one plugin. Each friend pastes one command.

## Requirements

| Who | Needs |
| --- | ----- |
| Server | Paper 1.21.8 or newer (1.21.8 to 1.21.11 with Java 21, 26.x with Java 25), on **Linux x86_64 or ARM64** (aarch64, such as a Raspberry Pi 4 or 5). The plugin bundles a helper for each and picks the right one. On other platforms (Windows-hosted servers, for example) the commands still work but the helper doesn't start, and `tailcraft status` says why. Outbound internet; no inbound ports. |
| Build machine | Go 1.27.5 or newer and Java 21 (see [DEVELOPMENT](docs/DEVELOPMENT.md#toolchain-macos-dev)). For the script: SSH access to the server. |
| Friends | Minecraft Java Edition for the server's version, on Windows 10 or 11, Linux (x86_64, ARM64 or ARMv7) with a systemd user session, or macOS (Intel or Apple silicon). No admin rights needed. |

The plugin doesn't care where the server lives on disk. It keeps everything in `plugins/TailCraft/` and reads the game port from Paper.

## Server owner

### 1. Install the plugin

**With the script** (any Linux server you can SSH into). Run from the repo root:

```bash
deploy/install-server.sh [--release vX.Y.Z] <ssh-host> <server-dir> [systemd-service]
```

- `--release vX.Y.Z` installs that GitHub release. It needs the `gh` CLI, logged in with access to the repo. The script downloads the jar and `SHA256SUMS`, checks the jar's checksum, and stops before touching the server if it does not match. Prefer this for real installs; without it the script builds from your checkout.

- `<server-dir>` is the folder that holds the Paper jar and `plugins/`, for example `/opt/minecraft`.
- With a systemd service name, the script restarts the server and waits until the helper is up. Without one, restart the server yourself.

<!-- x-release-please-start-version -->
Example: `deploy/install-server.sh --release v1.0.2 mc-box /opt/minecraft minecraft`
<!-- x-release-please-end -->

The script checks that the server is Linux x86_64 or aarch64 and has a `plugins/` folder, then gets the jar (the release, or a local build) and installs it as `plugins/TailCraft.jar`, replacing any older copy. The jar gets the same owner as `plugins/`.

**By hand** (any host, including hosting panels):

1. Get the jar: download `TailCraft-<version>.jar` and `SHA256SUMS` from the [latest release](https://github.com/CadenCopper/tailcraft/releases/latest) and check it with `shasum -a 256 -c SHA256SUMS --ignore-missing` (`sha256sum` on Linux). Or build it: `cd plugin && ./gradlew build` makes `plugin/build/libs/TailCraft-<version>.jar`.
2. Copy it into the server's `plugins/` folder and delete any older `TailCraft-*.jar`.
3. Restart the server with a full stop and start. `/reload` is not supported.
4. In the log, look for `[TailCraft] Helper ready at address …`.

Shared game hosts must allow plugins to run a bundled program and to make outbound UDP connections. This is untested on panels.

### 2. First-time setup

1. **Turn the whitelist on:** `whitelist on` in the console. A friend's key opens the tunnel; the whitelist makes sure only the Minecraft account you approved can play through it. `/tailcraft add` whitelists the player for you.
2. **Back up `plugins/TailCraft/state/`** together with your world. It is the server's identity. If it's lost, the address changes and every friend has to re-run the installer.
3. **Remove other tunnel plugins** you used to expose the server (playit, ngrok and so on).
4. **Config** (`plugins/TailCraft/config.yml`). Run `/tailcraft reload` after editing.
   - `target`: leave it at `127.0.0.1` unless `server-ip` in `server.properties` is set; then use that IP.
   - `dns-name`: leave empty. The DNS option is untested.
   - `join-script-url-windows` and `join-script-url-unix`: the friend installers the invite points to. Leave them empty: the invite then uses the scripts from this version's GitHub release.

### 3. Add a friend

1. In the console: `tailcraft invite` (in game, as an op: `/tailcraft invite`). It prints a PowerShell line for Windows (`Join-TailCraft`), a `curl ... | bash` line for Linux and macOS, and a link to [the friend page](docs/FRIENDS.md), which explains in plain words what the line does. In game, click a line to copy it. Send your friend the line for their computer and the link, or the ready-made message below.
2. Your friend sends back a key that starts with `nodekey:`.
3. Run `tailcraft add <their Minecraft name> <their key>`.
4. They join `localhost`. Allow up to 90 seconds after you add them.

| Command | Does |
| ------- | ---- |
| `tailcraft help` | Lists the commands you may use; in game, click one to fill it in |
| `tailcraft list` | Who is online and who is invited (names only) |
| `tailcraft remove <name> [--force]` | Kicks them, removes them from the whitelist and cuts their tunnel. Removing yourself in game needs `--force` |
| `tailcraft status` | Version, helper state and uptime, relay region, address, friend counts and rejected attempts |
| `tailcraft reload` | Re-reads config.yml, messages.yml and keys.yml; on any error the old settings stay |

Keys that aren't approved get no reply at all, so the server looks like it isn't there.

### 4. Close the port forward

Once a friend has joined through the tunnel, delete the port 25565 forward on your router. Players on your home network can still join directly at the server's LAN address.

### Upgrading

Install the new jar the same way as the first time: the script replaces the old `plugins/TailCraft.jar`, and by hand you delete the older `TailCraft-*.jar`. Then restart with a full stop and start. `plugins/TailCraft/` (friends, config and the server's identity) is kept, so friends who already joined don't need to do anything.

**From 0.x:** your `config.yml` keeps its old `join-script-url-windows` and `join-script-url-unix` values. On 0.x these pointed at copies of the friend scripts in a GitHub gist, and new invites keep using those old scripts until you clear them. Set both to `""` and run `tailcraft reload`; invites then use the scripts from your version's GitHub release. TailCraft logs a warning at start and on reload while either value still points at a gist.

## Friends (Windows)

Send your friend this, with the line and the link from `tailcraft invite` filled in:

> Here's how to join my Minecraft server. It sets up a private tunnel to it with TailCraft. No admin rights needed, and you can remove it with one line later. This page explains what it does, and how to read the script first if you'd like: `<the link from tailcraft invite>`
>
> 1. Open **Windows PowerShell** (Start menu, type "PowerShell"). Don't choose "Run as administrator".
> 2. Paste this line and press Enter:
>    `<the Windows line from tailcraft invite>`
> 3. It prints five steps as it works, then `Your key: nodekey:…`, and copies the key to your clipboard. Send it to me. It's safe to share.
> 4. If Windows Security asks about `tailcat`, either answer works. If it asks for an admin password, press Cancel.
> 5. In Minecraft: Multiplayer > Add Server > Server Address: `localhost`. Join once I say you're added. The first time can take up to 90 seconds.
>
> From then on, just start Minecraft and join `localhost`. The tunnel starts by itself when you log in to Windows, with no window.

### Troubleshooting

- **Can't connect:** wait 90 seconds. The tunnel checks itself every 30 seconds and restarts after two failures, for example after the server restarts.
- **Is it running?** In PowerShell: `Get-ScheduledTask TailCraft | Select-Object State`. It should say `Running`.
- **See what it's doing:** `Stop-ScheduledTask TailCraft`, then run `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\TailCraft\watchdog.ps1" -Address '<address from the invite>'` (the policy switch applies to that one window only, as it does for the scheduled task) and read its output. Afterwards, `Start-ScheduledTask TailCraft` turns the hidden tunnel back on.
- **Port 25565 is taken:** a Minecraft server running on the friend's own PC uses the same port. Stop it first.
- **Uninstall:** see [Removing TailCraft from a friend's computer](#removing-tailcraft-from-a-friends-computer).

## Friends (Linux and macOS)

On macOS the installer downloads tailcat built by the same TailCraft release and checks it against that release's `SHA256SUMS`.

Send your friend this, with the line and the link from `tailcraft invite` filled in:

> Here's how to join my Minecraft server. It sets up a private tunnel to it with TailCraft. No `sudo` needed, and you can remove it with one line later. This page explains what it does, and how to read the script first if you'd like: `<the link from tailcraft invite>`
>
> 1. Open a terminal (on macOS: Terminal, in Applications > Utilities). Don't use `sudo`.
> 2. Paste this line and press Enter:
>    `<the macOS/Linux line from tailcraft invite>`
> 3. It prints five steps as it works, then `Your key: nodekey:…`, and copies it to the clipboard when it can. Send it to me. It's safe to share.
> 4. In Minecraft: Multiplayer > Add Server > Server Address: `localhost`. Join once I say you're added. The first time can take up to 90 seconds.
>
> From then on, just start Minecraft and join `localhost`. The tunnel starts by itself when you log in.

On Linux the tunnel runs as the systemd user service `tailcraft.service`, installed in `~/.local/share/tailcraft`. On macOS it is the LaunchAgent `dev.cadencopper.tailcraft`, installed in `~/Library/Application Support/TailCraft`.

### Troubleshooting

- **Can't connect:** wait 90 seconds. The tunnel checks itself every 30 seconds and restarts after two failures.
- **Is it running? (Linux)** `systemctl --user status tailcraft`; its output is in `journalctl --user -u tailcraft`.
- **Is it running? (macOS)** `launchctl print gui/$(id -u)/dev.cadencopper.tailcraft`.
- **"needs a systemd user session" (Linux):** the installer stopped before installing anything. Most desktop Linux has one; a bare server or container may not.
- **Port 25565 is taken:** a Minecraft server running on the friend's own computer uses the same port. Stop it first.
- **Uninstall:** see [Removing TailCraft from a friend's computer](#removing-tailcraft-from-a-friends-computer).

## Removing TailCraft from a friend's computer

Removing it stops the tunnel, deletes the background service (the scheduled task, systemd user service or LaunchAgent) and deletes TailCraft's folder. It needs no admin rights. Afterwards, run `/tailcraft remove <name>` on the server so the key is no longer approved.

The friend's tailcat key is kept unless they ask for it to be deleted, so a friend who installs again later gets the same key back; the server owner just adds it again. Delete the key when they're done for good.

To build the removal line, take the line you sent from `tailcraft invite` and change only its ending:

| Computer | Invite line ends with | Change it to | Also delete the key |
|---|---|---|---|
| Windows | `Join-TailCraft -Address '<address>'` | `Join-TailCraft -Uninstall` | `Join-TailCraft -Uninstall -RemoveKey` |
| Linux and macOS | `bash -s -- '<address>'` | `bash -s -- --uninstall` | `bash -s -- --uninstall --remove-key` |

Send your friend this, with the removal line filled in:

> 1. Open **Windows PowerShell** (on Linux or macOS, a terminal). Don't run it as administrator or with `sudo`.
> 2. Paste this line and press Enter:
>    `<the removal line>`
> 3. It prints `TailCraft removed:` and what it deleted. You can delete the server from your Minecraft server list.

**If the removal line doesn't work** (for example, the script link is gone), remove TailCraft by hand. Each block is safe to run when parts of it are already gone.

Windows, in PowerShell. Restart the PC after the first line, then run the second:

```powershell
Unregister-ScheduledTask -TaskName TailCraft -Confirm:$false
Remove-Item -Recurse -Force "$env:LOCALAPPDATA\TailCraft"
```

Linux:

```bash
systemctl --user disable --now tailcraft.service
rm -f ~/.config/systemd/user/tailcraft.service && systemctl --user daemon-reload
rm -rf ~/.local/share/tailcraft
```

macOS:

```bash
launchctl bootout "gui/$(id -u)/dev.cadencopper.tailcraft"
rm -f ~/Library/LaunchAgents/dev.cadencopper.tailcraft.plist
rm -rf ~/Library/Application\ Support/TailCraft
```

To delete the key by hand as well, delete the `client-default` files from tailcat's key folder. Leave any other files there, since other tailcat tools may use them:

- Windows: `%AppData%\tailcat\keys`
- Linux: `~/.config/tailcat/keys`
- macOS: `~/Library/Application Support/tailcat/keys`

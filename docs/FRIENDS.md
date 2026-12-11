# Joining a friend's TailCraft server

A friend runs a Minecraft server with TailCraft and sent you a line to paste. This page explains what that line does, so you can decide for yourself before you run it.

## The short version

- It installs **tailcat**, a small open-source program from Tailscale. tailcat makes a private, encrypted tunnel from your computer to your friend's server, so you can join it as `localhost` in Minecraft.
- It needs **no admin rights** and changes **nothing outside your own user account**.
- You can **remove all of it** later with one line.
- Only run a line from someone you know. Pasting commands from strangers is how people get scammed, so it's good to be careful.

## What the line looks like

On Windows the line looks like this (in yours, the version and the address differ):

<!-- x-release-please-start-version -->
```
irm 'https://github.com/CadenCopper/tailcraft/releases/download/v1.0.2/join.ps1' | iex; Join-TailCraft -Address 'tc...'
```
<!-- x-release-please-end -->

It has three parts:

| Part | What it means |
|---|---|
| `irm '…join.ps1'` | Download the setup script from TailCraft's releases on GitHub. |
| `\| iex` | Load it. Loading only adds a command called `Join-TailCraft`; nothing is installed yet. |
| `Join-TailCraft -Address 'tc...'` | Run that command with your friend's server address. This step does the setup below. |

On Linux and macOS it's `curl -fsSL '…join.sh' | bash -s -- 'tc...'`, which downloads the same kind of script and runs it with the address.

**Check the link.** Normally it starts with `https://github.com/CadenCopper/tailcraft/releases/download/`. If it points somewhere else, ask your friend why before you run it.

## What it does, step by step

The setup prints these same five steps as it goes:

1. **Checks that port 25565 on your computer is free.** The tunnel uses it. If a Minecraft server is already running on your computer, the setup stops and tells you.
2. **Downloads tailcat** from Tailscale's own releases on GitHub. On macOS it comes from TailCraft's release instead. Then it checks the file's SHA-256 fingerprint, a kind of checksum, against the one written in the script. If they don't match, it deletes the file and installs nothing.
3. **Puts tailcat in a folder in your user account**, along with a small restart helper. The helper checks the connection every 30 seconds and restarts the tunnel if your friend's server restarts.
4. **Makes your key.** A key has two halves. The private half stays on your computer. The public half (starting with `nodekey:`) is what you send your friend. It's safe to share: it only tells the server to let *you* in.
5. **Starts the tunnel in the background**, and sets it to start again whenever you log in. No window stays open.

Then it shows your key, copies it to your clipboard, and tells you what to do next.

## What it creates

| | Windows | Linux | macOS |
|---|---|---|---|
| Program folder | `%LOCALAPPDATA%\TailCraft` | `~/.local/share/tailcraft` | `~/Library/Application Support/TailCraft` |
| Background task | Scheduled task `TailCraft` | systemd user service `tailcraft.service` | LaunchAgent `dev.cadencopper.tailcraft` |
| Your key | `%AppData%\tailcat\keys` | `~/.config/tailcat/keys` | `~/Library/Application Support/tailcat/keys` |

That's everything. It doesn't install anything else.

## What it doesn't do

- **No admin rights, no system settings.** It never asks for an admin password and doesn't change firewall rules. On Windows a firewall pop-up may still appear; see below.
- **Nothing new can reach your computer.** The tunnel only listens on your own computer (`localhost`), so nobody else on your network can use it. It opens no ports on your router. tailcat refuses every connection that comes *to* you: your friend's server can only answer the connection your Minecraft starts.
- **It only reaches your friend's Minecraft server.** It can't be used to get to anything else on their network.
- **It doesn't read your files or send data anywhere else.** Your game traffic is encrypted end to end. When a direct connection isn't possible, it passes through Tailscale's relay servers, which can't read it.

## The Windows Security pop-up

The first time the tunnel starts, Windows may say it "has blocked some features of tailcat.exe". **Either answer works.**

- If you allow it, tailcat can sometimes connect to your friend directly, which can be faster.
- If you cancel, everything still works through the relays.
- If it asks for an admin password you don't have, just press Cancel.

## Read it before you run it (optional)

If you'd like to look at the script first, save it, open it, then run the file you read. The link is the one inside the line your friend sent.

**Windows**, in PowerShell:

```powershell
irm '<the link from your line>' -OutFile "$env:TEMP\tailcraft-join.ps1"
notepad "$env:TEMP\tailcraft-join.ps1"
```

Read it. The top explains what it does in plain words. Then run the file you read:

```powershell
Get-Content -Raw "$env:TEMP\tailcraft-join.ps1" | iex; Join-TailCraft -Address '<the address from your line>'
```

This works even when Windows blocks scripts from running, because it runs the text you read rather than the file. That's also why the original line uses `iex`.

**Linux and macOS**, in a terminal:

```bash
curl -fsSL -o tailcraft-join.sh '<the link from your line>'
less tailcraft-join.sh
bash tailcraft-join.sh '<the address from your line>'
```

In `less`, press `q` to quit.

Every release also lists a SHA-256 fingerprint for each file in `SHA256SUMS` on the release page. To compare, run `Get-FileHash "$env:TEMP\tailcraft-join.ps1"` on Windows or `shasum -a 256 tailcraft-join.sh` on Linux and macOS. For an extra check that the file was built by TailCraft's own release process, see [SECURITY.md](../SECURITY.md#checking-a-download).

## Check that it's running

- **Windows:** `Get-ScheduledTask TailCraft | Select-Object State` should say `Running`.
- **Linux:** `systemctl --user status tailcraft`
- **macOS:** `launchctl print gui/$(id -u)/dev.cadencopper.tailcraft`

If Minecraft can't connect, wait 90 seconds and try again. The tunnel restarts itself after your friend's server restarts.

## "Invalid session" when you join

This error comes from Minecraft's own login, not from the tunnel. It means your launcher's sign-in is stale, usually an old Mojang account login. In the Minecraft Launcher, sign out, sign back in with your Microsoft account, then join `localhost` again.

## Remove it

Paste your line again, with the end changed:

- **Windows:** replace `-Address 'tc...'` with `-Uninstall`.
- **Linux and macOS:** replace `'tc...'` with `--uninstall`.

That stops the tunnel and deletes the background task and the program folder. Your key is kept, so you can join again later without a new one. To delete the key as well, add `-RemoveKey` on Windows or `--remove-key` on Linux and macOS.

If the link no longer works, [INSTALL.md](../INSTALL.md#removing-tailcraft-from-a-friends-computer) has the steps to remove it by hand.

## Questions

Ask the friend who runs the server. To report a problem with TailCraft itself, open an issue on [GitHub](https://github.com/CadenCopper/tailcraft/issues).

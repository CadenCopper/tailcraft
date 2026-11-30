# Security policy

## Reporting a vulnerability

Please report security problems privately through GitHub's private vulnerability reporting: open the repository's **Security** tab and click **Report a vulnerability**. (It is enabled when the repository goes public.)

Never report a vulnerability in a public issue, pull request or discussion.

Include what you found, how to reproduce it, and which version you tested. Leave out real server addresses, node keys and player names. You'll get a reply as soon as the maintainer can, and a fix is released before the details are made public.

## Checking a download

Every release lists the SHA-256 of each file in `SHA256SUMS`. The friend scripts also check the tailcat they download against fingerprints built into the script.

Releases made after the repository went public also carry a GitHub build attestation, which proves the file was built by this repository's release workflow from the tagged commit. To check one with the [GitHub CLI](https://cli.github.com/):

```bash
gh attestation verify TailCraft-<version>.jar --repo CadenCopper/tailcraft
```

## Scope

- the helper (the bundled Go program that runs the tunnel);
- the gate (the helper's check that only approved friend keys get a reply);
- the Paper plugin;
- the friend scripts (`join/join.ps1` and `join/join.sh`).

Problems in tailcat itself or in Tailscale's relays belong to [Tailscale](https://github.com/tailscale/tailcat/security). Problems in Paper belong to PaperMC.

## Supported versions

Only the latest minor version gets security fixes. Update to it before reporting.

A release with a security problem is withdrawn once the fix is out. Its release page then says so at the top and names the release to use instead. Its jar is removed, and its friend scripts are replaced with the fixed ones.

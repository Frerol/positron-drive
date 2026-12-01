# Security policy

Positron Drive is a personal, community project maintained in spare time. Security reports are welcome and handled on a best-effort basis.

## Reporting a vulnerability

Please report vulnerabilities **privately** through GitHub: open the repository's **Security** tab and choose **Report a vulnerability**. Do not open a public issue, pull request or discussion for a security problem.

Include what you can of:

- the Positron Drive version (`--appimage-extract-and-run --versions` prints it) and your distribution and desktop;
- what an attacker can do, and what they need first (another local user, access to your session, a crafted file in your drive…);
- steps to reproduce, or a proof of concept that does not touch anyone else's data or account.

Never include your Proton password, session tokens, `rclone.conf`, keyring contents or files from your drive in a report.

You can expect an acknowledgement within about a week. Once a fix is released, the report can be published with credit if you wish.

## Supported versions

Only the latest release on [GitHub Releases](https://github.com/Frerol/positron-drive/releases) receives fixes. Releases before v0.4.0 were published under the old name and are not supported.

## Scope

In scope: the code in this repository and the AppImage built from it, including the controller, `AppRun`, the tray and settings window, the systemd unit, the Dolphin integration, the build scripts and the rclone patches in `patches/`.

Report elsewhere:

- **Proton's services, apps or the official Proton Drive CLI:** to Proton, through [Proton's security page](https://proton.me/security/bug-bounty) or their support.
- **rclone itself** (outside the patches in `patches/`): to the [rclone project](https://github.com/rclone/rclone/security).
- **The community `protondrive` wrapper:** to [its repository](https://github.com/danslabs/protondrive-for-linux).

If you are not sure where a problem belongs, report it here and it will be forwarded.

## How the app protects your data

[Architecture § Security model](docs/architecture.md#7-security-model) describes the design: credentials stay in your keyring and a private `rclone.conf`, the rclone remote-control socket is only reachable from a private runtime directory, the cache keeps readable copies of your files (use disk encryption if that matters to you), and every input of the build is pinned by tag, commit or checksum.

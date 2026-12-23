<p align="center"><img src="app/positron-drive.svg" alt="Positron Drive icon" width="128" height="128"></p>

<h1 align="center">Positron Drive</h1>

<p align="center"><a href="https://ko-fi.com/P2S82BD7LL"><img src="https://img.shields.io/badge/Ko--fi-Support%20the%20project-FF5E5B?logo=ko-fi&amp;logoColor=white" alt="Support the project on Ko-fi"></a></p>

A community Linux AppImage for signing in to Proton Drive, mounting it as a folder, and choosing which files stay available offline. The project is independent and is not affiliated with or supported by Proton AG. This is a third-party application not officially supported by Proton. Positron Drive is an independent project. It is not affiliated with, endorsed by or related to Posit PBC or its Positron code editor.

**AI disclosure.** This project was developed with generative AI assistance. Codex and Claude Code helped write the interface, packaging scripts, rclone patches, tests, icon and documentation.

**Documentation:** [user guide](docs/user-guide.md) · [architecture](docs/architecture.md) · [rclone patches](docs/rclone-patches.md) · [Dolphin integration](docs/dolphin-integration.md) · [building](docs/build.md) · [testing](docs/testing.md) · [all docs](docs/README.md) · [security policy](SECURITY.md)

## Download and run

Get the AppImage and its checksum from [Releases](../../releases). In the download directory, run:

```bash
sha256sum -c PositronDrive-linux-x86_64.AppImage.sha256
chmod +x PositronDrive-linux-x86_64.AppImage
./PositronDrive-linux-x86_64.AppImage
```

The release targets **Linux x86-64** desktop sessions with systemd, FUSE 3 and `fusermount3`. The setup window uses Qt 6 Widgets. KDialog or Zenity provides a menu on desktops without Qt. Browser login uses the host browser, a Secret Service provider such as a compatible desktop keyring, and `secret-tool`. The optional tray needs Qt 6 Widgets and a desktop that supports tray icons. If the AppImage runtime cannot mount its own image, try `./PositronDrive-linux-x86_64.AppImage --appimage-extract-and-run`. Drive mounting itself still requires FUSE 3.

## Using the drive

1. Choose **Sign in and configure**. The official Proton CLI opens Proton's sign-in page. After signing in, the app configures its dedicated rclone remote.
2. Turn on **Mount Proton Drive**. Open `~/ProtonDrive` from the app, tray menu, or file manager.
3. Optionally turn on **Open at login** to have Positron Drive open in the tray and mount the drive when your desktop session starts. This is off by default. The drive is mounted only while the app is open: **Quit** unmounts it.
4. Optionally set a **Cache limit**, or use the Dolphin integration's **Free cached space** action to delete a file's local copy. The file remains visible in the mounted folder and available to download again.
5. Choose the interface language under **Language**: English, Português (Brasil), or the system default. The same choice applies to the Dolphin integration.

Close the setup window to keep the app available in a supported system tray. The circle on the tray icon shows the state: green with a plus while mounted, red with a minus while not, amber without a connection, and red with an exclamation mark for an expired session or an error. The tray menu can reopen the settings or the mounted folder. **Quit** waits for any settings action in progress and asks before unmounting a mounted drive. The tray starts when you launch the AppImage.

If your Proton session expires while the drive is mounted, unmount it, choose **Sign in and configure**, then mount it again.

How the drive behaves:

- **On demand.** The mount lists folders and downloads file content when applications read it. Copies and edits go to the local cache first and are uploaded in the background; the window and tray show how many files are waiting. Verify important uploads on the web or on another device before unmounting. Preview generators can download content by reading the file.
- **Changes made elsewhere** appear within about a minute, as the app follows Proton Drive's change events.
- **Offline.** Saved folder listings and fully cached files stay usable without a connection, also after a restart. If you have signed in before, the drive can mount without a connection and stays read-only until it reaches Proton Drive. If the connection drops after startup, you can still edit cached files and the app uploads those edits when the connection returns. Renaming, moving, deleting and creating folders require a connection (see [Offline use](docs/user-guide.md#offline-use)).
- **Cache.** Files you open stay cached for an hour after their last use. The Dolphin integration can free selected files' local copies, and an optional **Cache limit** caps the cache size.
- **Dolphin integration** (KDE, optional, on by default): badges show whether each file and folder is kept, temporarily cached or not cached, and the drive folder shows the tray's state circle. A **Keep in cache** switch in the context menu downloads one or more files and keeps them available offline across remounts; kept files changed elsewhere are downloaded again automatically. **Free cached space** deletes the selected files' local copies, kept or not. Places gets a *Positron Drive* entry while the drive is mounted, and open folders reload by themselves after changes made elsewhere. See [Dolphin integration](docs/dolphin-integration.md).

## Components and local state

| Component | Role |
| --- | --- |
| Official `proton-drive` 0.9.0 | Browser login and the official CLI session in the host keyring |
| Community `protondrive` wrapper | Imports the authenticated session into rclone |
| Patched rclone v1.76.1 | Provides FUSE, the VFS disk cache, uploads, targeted cache eviction, pinning, offline use of cached files, mounting without a connection and following Proton Drive's change events |
| AppRun and systemd user service | Install user-level support files, provide setup actions, and run rclone under the user service while the app is open |
| Qt 6 tray helper | The settings window and the tray icon, which shows the drive's state |
| Dolphin plugins | Cache badges, the **Keep in cache** switch, the **Free cached space** action, the drive's Places entry and automatic reloads in KDE Dolphin |

- Mount point: `~/ProtonDrive`.
- Supporting files, dedicated rclone configuration, and disk cache: `~/.local/share/positron-drive`.
- User service: `~/.config/systemd/user/positron-drive.service`, or the corresponding path under `XDG_CONFIG_HOME`.
- Control socket: `${XDG_RUNTIME_DIR}/positron-drive/rc.sock`, inside a user-private runtime directory. The socket provides rclone's remote API, so keep the directory private.
- Account configuration and cached content are local to the machine. The disk cache can contain readable file data. Keep the rclone config private, as it can contain session credentials.

The app checks for a mount already using `~/ProtonDrive`. Stop another mount there before switching to this app. The drive is mounted only while the app is open: quitting the app, logging out or the app being killed unmounts it. The service's executables are copied out of the AppImage, so updating the AppImage file does not disturb a running mount.

## Updating, troubleshooting, and removal

To update, use Gear Lever or another AppImage updater, or by hand: finish pending transfers, **Quit** the app (which unmounts the drive), and launch the new AppImage. The package refreshes its supporting executables on launch. Mount again to start the new version. Keep an earlier AppImage if you need to revert, and only switch versions after unmounting. Going back to v0.3.0 or earlier after a newer version has started once is not supported, because the first start moves the installation. Proton plans a new Proton Drive encryption model for the end of 2026 or early 2027; versions that predate it stop working once Proton switches, so keep the app up to date.

- **Browser login fails:** Check that your browser opens links from desktop applications, `secret-tool` is installed, and your desktop keyring is unlocked.
- **Mounting fails:** Check FUSE 3, your network, and `journalctl --user -u positron-drive.service`. The service recovers a disconnected mount belonging to this app. If another mount is using the folder, unmount it through its own client.
- **A file's cached content stays in use:** Close the file and wait for any upload or the rclone handle grace period before retrying.
- **No tray icon:** Check Qt 6 Widgets and whether your desktop session supports system tray icons. The settings window can run without a tray. KDialog or Zenity provides a fallback menu if Qt is unavailable.
- **Uploads fail with *You are using an outdated version of the app*:** versions before v0.4.0-rc6 lack the upload verifier Proton now requires. Update the app.
- **Dolphin shows old badges or no drive badge after an update:** close every Dolphin window and open it again; a running Dolphin keeps the plugin it loaded.
- **Stop opening at login or uninstall:** turn **Open at login** off to stop the app from opening, and so mounting, at login. To uninstall, finish transfers, turn **Dolphin integration** off, **Quit**, remove the AppImage and `~/.config/systemd/user/positron-drive.service`, then run `systemctl --user daemon-reload`. Remove `~/.local/share/positron-drive` and `~/.config/positron-drive` only if you also want to discard the local credentials, cached file data and settings. See [Uninstalling](docs/user-guide.md#11-uninstalling).

## Build, test, and maintain

See [Building and releasing](docs/build.md) for pinned dependencies, the build command and how to update a dependency, and [Testing](docs/testing.md) for the automated tests and the release checklist. Contributors and coding agents follow [AGENTS.md](AGENTS.md). The [rclone patches](docs/rclone-patches.md) add `vfs/evict-file` (frees a file's cached copy and, with `unpin=true`, stops keeping it; refuses busy files), `vfs/pin-file` (keeps a file in the cache), offline use of cached files (last known listings saved on disk, no cache loss on a missing hash, automatic download of kept files that changed elsewhere, a read-only mount until the backend connects), a Proton Drive backend that keeps its session after temporary errors, can start without a connection and follows Drive events, and a mount type KDE does not list as a network share; two more pairs of patches to the Go libraries the backend uses add Drive events and the upload verifier Proton requires.

## Support

Positron Drive is free and maintained in spare time. If it is useful to you, you can support it on [Ko-fi](https://ko-fi.com/P2S82BD7LL). The app shows its version and links there from **About** in the settings window and the tray menu.

## Licensing and publication

Positron Drive's own code is MIT-licensed (see [LICENSE](LICENSE)). Each bundled component retains its upstream license. The AppImage includes the rclone and official CLI license notices, the community wrapper's GPLv3 license and corresponding source, the notices of every Go module linked into the bundled Go programs, and the rclone patch and tray source. See [Building and releasing](docs/build.md) for upstream references. Access to Proton's hosted service is governed by Proton's terms and integration guidelines. Review the service integration requirements and all component notices before public redistribution. [Proton Drive SDK guidelines](https://github.com/ProtonDriveApps/sdk#usage-guidelines-for-personal-projects) · [Proton terms](https://proton.me/legal/terms)

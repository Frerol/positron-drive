# User guide

This guide covers everything a user of the AppImage needs. For how it works inside, see [Architecture](architecture.md).

## 1. Requirements

| Need | Why | How to check |
| --- | --- | --- |
| Linux **x86-64** desktop session | The bundled binaries are x86-64 only | `uname -m` prints `x86_64` |
| **systemd user session** | The mount runs as the user service `positron-drive.service` | `systemctl --user status` works |
| **FUSE 3** with `fusermount3` | rclone mounts the drive through FUSE | `command -v fusermount3` |
| **Secret Service** keyring (KWallet, GNOME Keyring, KeePassXC…) and `secret-tool` | The official Proton CLI stores its session there during sign-in | `command -v secret-tool`, keyring unlocked |
| A **web browser** that opens links from desktop apps | Sign-in happens on Proton's website | `xdg-open https://proton.me` |
| **Qt 6 Widgets** (recommended) | The settings window and the system tray icon | Most KDE and many GNOME systems have it |
| **KDialog** or **Zenity** (fallback) | A simple menu when the Qt window cannot start | `command -v kdialog zenity` |
| A desktop with a **system tray** (optional) | The tray icon | KDE Plasma has one. GNOME needs an AppIndicator extension |

The official Proton CLI is linked against the host glibc, so very old distributions may not run it.

## 2. Download and start

Download `PositronDrive-linux-x86_64.AppImage` and its `.sha256` file from the project's Releases page, then in the download folder:

```bash
sha256sum -c PositronDrive-linux-x86_64.AppImage.sha256
chmod +x PositronDrive-linux-x86_64.AppImage
./PositronDrive-linux-x86_64.AppImage
```

If the AppImage runtime cannot mount itself (common in containers or when `libfuse2` is missing), run it with `--appimage-extract-and-run`. Mounting the drive still needs FUSE 3.

On every start the AppImage copies its helper programs to `~/.local/share/positron-drive/bin` and the user service to `~/.config/systemd/user/` (only files that changed are replaced), then reloads systemd. The mount runs from those copies, so replacing or updating the AppImage file does not disturb it; it still runs only while the app is open.

Other command-line options:

| Option | Effect |
| --- | --- |
| `--versions` | Prints the Positron Drive version first, followed by the bundled rclone and Proton CLI versions and the wrapper help |
| `--install-components` | Only installs or refreshes the helper programs and the user service, then exits |

## 3. First sign-in

This is a third-party application not officially supported by Proton.

1. Make sure the drive is **not** mounted (sign-in is disabled while it is).
2. Choose **Sign in and configure**. Your browser opens Proton's sign-in page through the official Proton Drive CLI.
3. Finish signing in, including two-factor authentication if you use it.
4. The app imports the session into its own rclone configuration as the remote `positron-drive:`. The window shows *Sign-in and drive configuration completed.*

Run sign-in again whenever the session expires or you want to switch accounts. Unmount first.

## 4. The settings window

| Control | What it does |
| --- | --- |
| **Mount Proton Drive** (switch) | On: starts the user service and waits up to 20 seconds for `~/ProtonDrive` to be ready. Off: unmounts. If files are still waiting to be uploaded, you are asked first (see [Uploads](#uploads)). |
| **Open at login** (switch) | On: Positron Drive opens in the tray (without the window) when your desktop session starts and mounts the drive. Off: it no longer opens at login. It does **not** mount or unmount right now; the two switches are independent. Off by default. It follows the AppImage when it moves: if you move or rename the file, or Gear Lever updates it, open the app once from the new file. |
| **Sign in and configure** | Runs the sign-in flow. Only available while unmounted. |
| **Open mounted folder** | Opens `~/ProtonDrive` in your file manager. Only available while mounted. |
| **Dolphin integration** (switch) | Shown only when Dolphin is installed; on by default. Adds cache badges, a **Keep in cache** switch, a *Positron Drive* entry in Places and automatic reloads to Dolphin (see [Dolphin integration](dolphin-integration.md)). The first time, log out and back in once; the window says so until then. After an update, close and reopen Dolphin. Off removes it. |
| **Cache limit** | **No limit** (default), **5 GB**, **10 GB**, **20 GB** or **50 GB**. Below it, while mounted: how much space the cache uses and how much of it is kept files. See [Cache size](#cache-size). |
| **Language** | **System default**, **English** or **Português (Brasil)**. See [Language](#6-language). |
| **About** | The Positron Drive version, what the app is, its notices (third-party app, not affiliated with Proton or Posit), its licence, and the [Ko-fi page](https://ko-fi.com/P2S82BD7LL) where you can support the project. |

The window re-reads the real state every 3 seconds, so it also reflects changes made from the tray, the command line or another session. While an action runs, all controls are disabled and a message such as *Updating…* is shown. If an action fails, the switch returns to the real state and an explanation appears under the buttons.

## 5. System tray

When Qt 6 Widgets is available and your desktop has a system tray, launching the AppImage shows the settings window **and** the Positron Drive icon in the tray. The tray icon's spiral is monochrome, like the other tray icons of KDE's Breeze theme: dark on a light colour scheme, light on a dark one. It follows the system colour scheme and changes when you switch it.

- **Left-click** the icon to open the settings window.
- **Right-click** for the menu: the current status (*Drive status: mounted / unmounted*, plus *uploading N files* while uploads are pending), **Settings**, **Open mounted folder**, **About** and **Quit**.
- Hover to see the status in the tooltip.
- The **circle on the icon** shows the state: **green with a plus** while the drive is mounted, **red with a minus** while it is not, **amber with a plus** when there is no connection (everything resumes by itself when the connection returns), and **red with an exclamation mark** when the session expired or another error stopped it. The menu, the tooltip and the settings window say which.
- The tray shows a **notification** when such a problem appears, when the drive mounts again after one, when the connection returns while the drive is still mounted, and when the drive stops being mounted without you turning it off in the window. Click it to open the settings.
- Closing the settings window keeps the tray running.
- **The drive is mounted only while Positron Drive is open.** **Quit** waits for any settings action in progress, then ends the app and unmounts the drive. When the drive is mounted, it asks first (**Quit and unmount** / **Cancel**); with files still waiting to be uploaded it also asks, and **Keep mounted** keeps the app open. If the drive cannot be unmounted, the app stays open and says so.
- If the app ends without asking (killed from the system monitor, logging out, shutting down), the drive is unmounted anyway. Pending uploads stay in the cache and are uploaded the next time you mount.
- Launching the AppImage again while the app is running shows its window instead of starting a second copy.

If your desktop has no tray, the settings window is the app: closing it quits the same way, asking first when the drive is mounted. If Qt cannot start at all, a KDialog or Zenity menu with the same actions appears instead.

## 6. Language

The whole app is available in **English** and **Brazilian Portuguese**: the settings window, the tray menu, the KDialog/Zenity menu, the controller's messages and the Dolphin actions and notifications.

Choose the language in the **Language** (*Idioma*) list of the settings window, or the **Language** item of the KDialog/Zenity menu:

| Choice | Effect |
| --- | --- |
| **System default** | Portuguese when your desktop language is any Portuguese locale (`pt_BR`, `pt_PT`…), English otherwise. This is the default. |
| **English** | Always English. |
| **Português (Brasil)** | Always Brazilian Portuguese. |

The window and tray menu change immediately. Dolphin uses the new language the next time you open a context menu. The choice is saved in `~/.config/positron-drive/language` (or under `$XDG_CONFIG_HOME`), and choosing **System default** deletes that file. When reading the first line of that file, each component trims spaces and tabs. Non-breaking spaces make the saved choice invalid, so the app follows the system locale.

## 7. Working with the mounted drive

`~/ProtonDrive` behaves like a normal folder, but content is fetched on demand:

- **Listing** folders asks Proton Drive for the directory entries. It needs a connection the first time.
- **Changes made elsewhere** (on the web or another device) show up within about a minute: the app follows Proton Drive's change events. With the Dolphin integration on, an open Dolphin folder reloads by itself.
- **Reading** a file downloads the parts that are read into the VFS cache. Thumbnail and preview generators in file managers read files too, so browsing a folder of photos can download them.
- **Writing** (copy in, edit, save) goes to the local cache first and is uploaded in the background. Closing the file does not mean the upload has finished; see [Uploads](#uploads).
- **Before unmounting, shutting down or switching versions**, give uploads time to finish and check important files on the web or another device.

The cache can hold readable copies of your files. It lives in your home directory with private permissions; protect your account and disk accordingly.

## 8. Managing the cache

### Free cached space (KDE Dolphin)

With the [Dolphin integration](dolphin-integration.md) on, select one or more regular files under `~/ProtonDrive`, right-click the selection and choose **Free cached space** (*Liberar espaço do cache*). The action is enabled when the cache holds content for at least one selected file. It deletes each local copy, and a kept file stops being kept by the same action, without asking. The files stay visible and are downloaded again the next time something reads them.

A file that is open, has unsaved changes or has an upload pending is not freed and keeps its pin: nothing is lost. The others in the selection are still freed, and one notification reports the result. Possible messages:

| Message | Meaning |
| --- | --- |
| *Cached content removed.* | Done, for a single file. |
| *The file already has no cached content.* | Nothing was stored locally for that single file. |
| *N files freed from the cache.* | Done, for a selection. |
| *N files freed from the cache; M are open or waiting to be uploaded. Try again later.* | The N were freed; close the M or wait for their uploads, then try again. |
| *Could not free the cache. Check that the drive is mounted, then try again.* | rclone did not answer, usually because the drive is not mounted. With several files, *Files processed: N of M.* says how many were handled before it stopped. |

Only files can be freed, not folders. **Without the Dolphin integration (another desktop, or turned off) there is no way to free one file by hand.** Files that are not kept are still removed one hour after their last use, and by the cache limit described below; kept files already need Dolphin.

### Keep files in the cache (KDE Dolphin)

With the [Dolphin integration](dolphin-integration.md) on (the **Dolphin integration** switch in the settings window, on by default when Dolphin is installed; log out and back in once after turning it on), select one or more regular files in `~/ProtonDrive`, then right-click the selection and use the **Keep in cache** (*Manter no cache*) switch. It is checked when all selected files are kept. Folders, symlinks and files outside the drive are ineligible.

- Turning it **on** downloads each selected file in full and protects it from rclone's automatic cleanup, including after a remount or reboot. Files already kept stay kept.
- Turning it **off** returns the selected files to normal cleanup.

If a file would exceed the cache limit, the operation stops there. Files already kept in that operation stay kept. For a selection of several files, a notification appears when the download starts, and a single summary notification reports the result of pinning or unpinning.

Dolphin also shows cache badges on files and folders.

| Badge | Meaning |
| --- | --- |
| Green check | **Kept**: the whole file is in the cache and stays there; it opens without a connection. |
| Amber clock | **Temporary**: the whole file is in the cache for now, and is removed an hour after its last use (or sooner when the cache passes its limit). Turn **Keep in cache** on to keep it. |
| Green outline check | **Partial**: only part of the file, or none of it, is in the cache; opening it needs the connection. |

A folder shows the least complete cache state among its known files, including files in subfolders. It is **kept** when every file is kept, **temporary** when every file is fully cached and some are unpinned, and **partial** when at least one file is partly cached or uncached. Folders with no cached or pinned files show no badge. Dolphin uses the local cache, the pin list and saved folder listings to determine which files it knows about.

Dolphin's Places panel gets a *Positron Drive* entry with the tray icon, added once (remove it like any other place if you do not want it). It is hidden while the drive is not mounted, for example after you quit the app. The `~/ProtonDrive` folder itself carries the tray icon as a badge, with the same circle: green with a plus while the drive is mounted, red with a minus while it is not, amber while it is mounted without a connection, and red with an exclamation mark when the session expired.

Renaming or moving a kept file through the mount keeps it pinned. Deleting it through the mount drops the pin immediately. If you delete, rename or move the file elsewhere, the old path stops being kept after about 1½ hours once the mount sees it is missing. The app needs three successful checks, 30 minutes apart, before normal cache cleanup can remove the copy. Connection errors do not count, and remounting restarts the count.

### Cache size

Files you open are kept in the cache and removed one hour after their last use. Two limits also apply:

- **Free disk space:** while your disk has less than 5 GB free, unused files that are not kept are removed, oldest first. This is always on.
- **Cache limit** (*Limite do cache*, in the window or the fallback menu): when set, unused files that are not kept are removed while the cache is larger than the limit. The default is **No limit**. A new limit applies the next time the drive is mounted.

Kept files are never removed, so they must fit in the limit: turning **Keep in cache** on is refused when the kept files would use more than the limit, and a limit smaller than the kept files is refused with *Kept files use more space than this limit…*. Files that are open or not yet uploaded are never removed either; the cache can stay over the limit until they are closed and uploaded.

### Uploads

While files are being uploaded or wait to be uploaded, the settings window shows *Uploading N files…* under the switches, and the tray menu and tooltip show the count. rclone waits a few seconds after a file is closed before uploading it.

If you turn **Mount Proton Drive** off while uploads are pending, the app asks first:

- **Keep mounted** (default) leaves the drive mounted so uploads can finish.
- **Unmount anyway** unmounts now. Nothing is lost: pending changes stay in the cache and are uploaded the next time the drive is mounted. Until then they exist only on this computer.

Logging out or shutting down also stops the mount; pending uploads resume at the next mount in the same way.

### Offline use

While the drive is mounted, losing the connection does not hide what you already have:

- Previously listed folders keep their last known contents on disk. The app also saves the folders of kept files and their parent folders so you can browse to kept files after a restart.
- Files fully in the cache, including every kept file, open and read normally.
- Edits to fully cached files are saved locally and uploaded when the connection returns.
- Renaming, moving and deleting, and creating folders, need a connection: they fail with an error and change nothing.
- The circle on the tray icon turns amber and a notification says there is no connection: within seconds when the computer loses its network, and within about two minutes when the network is up but has no internet. It turns green again shortly after the connection returns.

If the drive is mounted without a connection, for example after a restart away from any network, it mounts **read-only**: saved folder listings and cached files work as above, but creating, editing, renaming or deleting files fails until the app reaches Proton Drive. The tray shows *no connection* meanwhile. The app keeps trying in the background with your saved session, and says so when the connection is back; the drive then works normally without remounting. This needs a saved session: after signing out, or if Proton no longer accepts the session, you need a connection to sign in again.

Opening a folder without a saved listing or reading file content that is missing from the cache needs a connection.

When a kept file changes on another device, a Drive notification for its folder can trigger a download of the new version shortly after the next event poll. The app groups nearby notifications and checks all kept files every 30 minutes as a fallback.

Changes made on the web or another device, such as a renamed or new file, appear in the drive within about a minute. With the Dolphin integration on, a Dolphin window already showing that folder reloads it by itself; otherwise press F5 or open the folder again.

## 9. Updating

With **Gear Lever** (or another AppImage updater), the app is offered as an update when a new version is released on GitHub: the AppImage carries its update information, and each release has the `.zsync` file updaters need. Otherwise, by hand:

1. Let uploads finish, then **Quit** Positron Drive (this unmounts the drive).
2. Launch the new AppImage. It refreshes the helper programs in `~/.local/share/positron-drive/bin` and the Dolphin integration.
3. Turn **Mount Proton Drive** on to run the new version.
4. With the Dolphin integration on, close every Dolphin window and open it again, so it loads the new plugins.

Keep the previous AppImage if you may want to go back, and only switch versions while unmounted. Your sign-in, cache and pins are kept. Going back to v0.3.0 or earlier after a newer version has started once is not supported, because the first start moves the installation.

**Keep the app up to date.** Proton plans to move Proton Drive to a new encryption model around the end of 2026 or early 2027; the date may shift. Once it does, versions of Positron Drive that predate the change stop working until updated. A version that supports the new model will be released as soon as rclone and Proton's command-line tool support it, and its release notes will say so.

## 10. Troubleshooting

| Problem | What to check |
| --- | --- |
| Sign-in fails | The browser opens links from apps; `secret-tool` is installed; the keyring is unlocked; the drive is unmounted. |
| *Sign in and configure Proton Drive first.* | No `positron-drive:` remote exists yet. Sign in. |
| *Your Proton session has expired* (red circle with an exclamation mark) | If the drive is still mounted, unmount it, choose **Sign in and configure**, and mount it again. If the unit is retrying a failed mount, the app pauses retries while you sign in and then mounts again. |
| *No connection to Proton Drive* (amber circle) | Nothing to do. If the connection dropped while the drive was mounted, cached files can still be edited and the changes are uploaded later. If the drive was mounted without a connection, it is read-only: cached files open and changes are blocked until the connection returns, then it becomes writable by itself. Check your network if it takes long. |
| Uploads fail with *You are using an outdated version of the app* | Versions before v0.4.0-rc6 lack the upload verifier Proton now requires. Update the app; files waiting in the cache are uploaded once it runs. |
| Mount switch turns itself off | Read the service log: `journalctl --user -u positron-drive.service -e`. Common causes: no network, expired session (sign in again), missing `fusermount3`. |
| *The mount folder is already in use.* | Something else is mounted at `~/ProtonDrive` (another rclone, the official client…). Unmount it with its own tool. The app never takes over a foreign mount. |
| *Transport endpoint is not connected* in the file manager | A previous rclone process died. Turn the mount on again; the service detaches the stale mount of this app automatically. |
| No tray icon | Qt 6 Widgets installed? Does the desktop show tray icons (GNOME needs an AppIndicator extension)? The window still works without a tray. |
| A file cannot be freed | It is open, being uploaded, inside rclone's short hold-open period, or pinned. Close it, wait a little, turn **Keep in cache** off if needed. |
| *Open Positron Drive to mount the drive. It stays mounted while the app is open.* | Launch the AppImage and mount the drive from the app. |
| Dolphin shows no badges or actions, or old ones after an update | Close every Dolphin window and open it again. Otherwise see [Dolphin integration § Troubleshooting](dolphin-integration.md#troubleshooting). |
| *A systemd user session is required…* | The app needs `systemctl --user`. It does not work in sessions without a systemd user manager. |

Useful commands:

```bash
systemctl --user status positron-drive.service      # is the mount service running?
journalctl --user -u positron-drive.service -e      # mount log
findmnt ~/ProtonDrive                                  # what is mounted there
~/.local/share/positron-drive/bin/positron-drive-control status   # what the app sees
```

## 11. Uninstalling

1. Let uploads finish.
2. In the settings window, turn **Open at login** off, then **Quit** (this unmounts the drive).
3. Delete the AppImage and `~/.config/systemd/user/positron-drive.service`, then run `systemctl --user daemon-reload`.
4. Turn **Dolphin integration** off in the window before deleting the AppImage: it removes the plugins, the `environment.d` file, the *Positron Drive* Places entry and its icon. Otherwise delete `~/.local/share/positron-drive/dolphin`, `~/.config/environment.d/positron-drive.conf` and `~/.local/share/icons/hicolor/scalable/places/positron-drive-place.svg` yourself and remove the entry from Dolphin's Places.
5. Optional: delete `~/.config/positron-drive` (the language and cache limit choices) and `~/.local/share/positron-drive` to discard the helper programs, the rclone configuration (which contains session credentials), the cache and the pins. Do this only after uploads have finished, because un-uploaded changes live in that cache.
6. Optional: remove the Proton CLI session from your keyring with your keyring manager, and delete the empty `~/ProtonDrive` folder.

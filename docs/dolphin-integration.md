# Dolphin integration

An optional part of the app for **KDE Plasma 6 / Dolphin** that shows how much of each file in `~/ProtonDrive` is in the local cache, lets you keep files in the cache or free their cached copies, shows the drive's state and keeps open folders current. It ships inside the AppImage, and the app installs and updates it for the current user.

## What it adds

| Feature | Details |
| --- | --- |
| **Badges** | A filled **green check** on files that are **kept** (whole file cached and pinned: it stays and works offline); an **amber clock** on files whose whole content is cached but **temporarily** (not pinned: cleanup removes it an hour after its last use, or sooner when the cache passes its limit); a white check with a green outline on files that are only **partly cached or not cached** (they need the connection). Folders show the least complete cache state among their known files, including subfolders. A folder with no cached or pinned files shows no badge. Badges appear only while `~/ProtonDrive` is mounted by this app. |
| **Drive badge** | `~/ProtonDrive` itself carries the tray icon as a badge wherever the folder appears, dark on a light colour scheme and light on a dark one, with the same circle: **green with a plus** while the drive is mounted, **red with a minus** while it is not, **amber with a plus** while it is mounted without a connection (read-only), and **red with an exclamation mark** when the session expired. The plugin reads it from `findmnt` and the backend's state file in the app's private runtime directory, never from rclone or the network. |
| **Places entry** | *Positron Drive* in the Places panel, pointing at `~/ProtonDrive`, with the tray icon (KDE recolours it for the colour scheme). Added once when the integration is installed, only into an existing places file and only when no entry for the folder exists; if you remove it, it stays removed until the integration is turned off and on again. It is hidden while the drive is not mounted (when the app is closed, for example) and shown again when it mounts; if you hide it yourself, it stays hidden. Turning the integration off removes it, but not an entry you made yourself. The Places panel shows no badges, so the state is shown on the folder itself. |
| **Reload after remote changes** | When Drive events report that a folder changed on the web or another device, open Dolphin windows (and KDE file dialogs) showing it or its parent reload within about two seconds of the mount learning of it. The mount appends the folders to `$XDG_RUNTIME_DIR/positron-drive/changed-dirs`; the plugin reads that file off the UI thread every two seconds and sends KDE's `KDirNotify` reload signal. Without the integration, press F5. |
| **Keep in cache** (*Manter no cache*) switch | Checked when every selected file is pinned. Turning it on downloads and pins the selected files, so rclone's automatic cleanup keeps them even after a remount. Turning it off returns all selected files to normal cleanup. |
| **Free cached space** (*Liberar espaço do cache*) action | Deletes the selected files' local copies; kept files stop being kept in the same action, without asking. Enabled when the cache holds content for at least one selected file. A file that is open or awaiting upload keeps its pin and its copy, and the others are still freed. |

The two actions appear in the context menu of one or more **regular files** under `~/ProtonDrive`. Folders, symlinks and files outside the drive are ineligible. When pinning several files, a desktop notification announces the start of the download. A single summary notification reports the result of pinning, unpinning or freeing the selection. If a file would exceed the cache limit, pinning stops there and previously completed pins stay in place. Labels and notifications follow the app's [language setting](user-guide.md#6-language), read each time a menu opens. Pins follow files renamed or moved inside the mount, and are dropped when the file is deleted through the mount.

## Turning it on and off

When Dolphin is installed, the settings window shows a **Dolphin integration** (*Integração com o Dolphin*) switch, on by default; the KDialog/Zenity menu has the same item. Without Dolphin the switch is hidden and nothing is installed.

- **On:** every time the app starts it installs or updates the plugins from the AppImage, so they always match the installed app, and writes `~/.config/environment.d/positron-drive.conf`, which adds the plugin folder to `QT_PLUGIN_PATH` for the whole session. Dolphin then loads the integration however it is started: from the menu, a terminal, `xdg-open` or another app. **The first time, log out and back in once**: only a new session reads `environment.d`. The window says so until then. **After an update, close every Dolphin window and open Dolphin again**: a running Dolphin keeps the plugins it loaded. It also adds the *Positron Drive* Places entry and its icon, once.
- **Off:** removes the plugins, the `environment.d` file, our Places entry (only while it still has our icon) and its icon. Dolphin windows already open keep the integration until they close; after the next login it is gone.

The app installs, for the current user only:

| Path | What |
| --- | --- |
| `~/.local/share/positron-drive/dolphin/plugins/kf6/overlayicon/positron-drive-overlay.so` | Badge plugin |
| `~/.local/share/positron-drive/dolphin/plugins/kf6/kfileitemaction/positron-drive-offline-actions.so` | Context-menu plugin |
| `~/.local/share/positron-drive/dolphin/{kept,temporary,partial}.svg` | File and folder badge images |
| `~/.local/share/positron-drive/dolphin/drive-{mounted,unmounted,offline,error}-{light,dark}.svg` | Drive badge images (the tray icon with its state circle, for light and dark colour schemes) |
| `~/.local/share/icons/hicolor/scalable/places/positron-drive-place.svg` | The Places entry's icon, recoloured by KDE (`ColorScheme-Text`) |
| Our bookmark in `~/.local/share/user-places.xbel` | The *Positron Drive* Places entry, hidden while the drive is not mounted (`control dolphin-place`) |
| `~/.config/environment.d/positron-drive.conf` | `QT_PLUGIN_PATH=…/positron-drive/dolphin/plugins${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}` |
| `~/.config/positron-drive/dolphin` | The choice, `on` or `off`. Absent means on |

It also removes what `scripts/install-dolphin.sh` installed in earlier versions (the `dolphin-positron-drive` launcher, the copy of Dolphin's desktop entry pointing at it, the Python `positron-drive-pin` helper and `~/.local/share/positron-drive-dolphin`), each only when its content shows it is ours.

The plugins are built at AppImage build time against the build host's Qt 6 and KF6, like the tray, so they need a host Qt and KF6 at least as new as the build host's.

## How it works

**Badges** (`app/dolphin/overlay.cpp`, a `KOverlayIconPlugin`):

1. For each file or folder Dolphin shows under `~/ProtonDrive`, it records the path and answers immediately with the last known badge.
2. In a background thread it checks `findmnt`: the mount must be `fuse.positron-rclone` (or `fuse.rclone`, from versions before v0.4.0-rc8) with source `positron-drive:`; otherwise no badge is shown. The mount ID is remembered so file sizes are re-read after a remount.
3. A file is **complete** when the data file in `cache/vfs/positron-drive/<path>` has the file's size, the metadata file in `cache/vfsMeta/positron-drive/<path>` reports the same `Size`, and its cached ranges (`Rs`) cover the file from start to end. A complete file listed in the pin list `cache/vfsPins/positron-drive.json` is **kept**; a complete file that is not is **temporary**; anything else is **partial**. A pinned file being downloaded again after a change on the remote shows as partial until it is complete.
4. For a folder, the worker combines file paths from the VFS cache, the pin list and the saved listings in `cache/vfsDirs/positron-drive/`. It walks those local sources for descendants. The folder is **kept** when every known file is kept, **temporary** when all are complete and some are unpinned, and **partial** when any is incomplete. A saved listing alone does not produce a badge.
5. `~/ProtonDrive` itself gets the drive badge: not mounted, mounted, mounted without a connection (`offline` or `disconnected`), or mounted with an expired session, from `findmnt` and the word in `$XDG_RUNTIME_DIR/positron-drive/backend-state`; dark or light like the tray (Qt's colour scheme, else the palette).
6. Tracked files and folders are re-checked every 3 seconds and Dolphin is told when a badge changes. At most 4096 paths are tracked; the least recently shown one is dropped first.

**Reloads**: every 2 seconds, in a background task, the same plugin reads what the mount appended to `$XDG_RUNTIME_DIR/positron-drive/changed-dirs` since its last read (NUL-terminated folder paths, relative to the drive; the mount starts the file afresh past 64 KiB, which the plugin notices from the size). For each folder and its parent it sends `KDirNotify::emitFilesAdded`, which makes Dolphin and KDE file dialogs list them again. It starts at the end of the file, so changes from before it loaded are not replayed. Paths that are absolute or step outside the drive are ignored.

It reads cache and runtime files directly and never calls rclone, so badges and reloads cost no network traffic. Set `POSITRON_DRIVE_CACHE_DIR` in Dolphin's environment to point it at a different cache directory.

**Actions** (`app/dolphin/offline-actions.cpp`, a `KAbstractFileItemActionPlugin`) read the pin list `cache/vfsPins/positron-drive.json` and, for freeing, the cache data under `cache/vfs/positron-drive/` once for the selection in a background task when the menu opens. When triggered, it starts one detached `positron-drive-control pin|unpin|release --notify FILE...` process. The controller checks that all paths are regular files under `~/ProtonDrive`, calls `vfs/pin-file` or `vfs/evict-file` for each in order on the app's rc socket (a one-hour timeout per pin call), and checks each pin answer's `pinned` field. See [rclone patches](rclone-patches.md#vfspin-file) and [rclone patches](rclone-patches.md#vfsevict-file) for what the calls do.

## Troubleshooting

| Problem | Check |
| --- | --- |
| No badges or actions, or old ones after an update | Close every Dolphin window and open Dolphin again. Is **Dolphin integration** on, and did you log out and back in once since turning it on? Is `~/ProtonDrive` mounted by the app? `tr '\0' '\n' < /proc/$(pidof -s dolphin)/environ \| grep QT_PLUGIN_PATH` must include `positron-drive/dolphin/plugins`. |
| *Could not update the cache* (*Não foi possível atualizar o cache*) | No connection, not enough disk space, the mount is not running, or the download took more than an hour. |
| *Kept files would use more space than the cache limit* | Raise **Cache limit** in the window, or turn **Keep in cache** off for other files. |
| **Free cached space** is disabled | None of the selected files has anything in the cache. Only regular files under `~/ProtonDrive` qualify. |
| A pinned file lost its badge after renaming | Pins follow renames made through the mount. A file renamed elsewhere stops being kept after about 1½ hours; keep it again under the new name. |
| No *Positron Drive* in Places | It is hidden while the drive is not mounted. If you removed it, turn the integration off and on to add it again. If you hid it yourself, show it with *Show Hidden Places*. |
| The drive also appears under *Remote* | Versions before v0.4.0-rc8 mounted with the type `fuse.rclone`, which KDE lists as a network share. Update the app; the old *Remote* entry then stays as an unused record in `~/.local/share/user-places.xbel`, which KDE no longer shows. |
| An open folder does not show a change made on the web | It reloads about a minute after the change, once the mount reads Drive's events. Press F5 if the integration is off. |

## Removal

Turn **Dolphin integration** off in the window. Turn **Keep in cache** off first if you want the cache to clean those files up normally; otherwise the pins stay in `~/.local/share/positron-drive/cache/vfsPins/` and keep protecting them.

## Development

`scripts/build-dolphin-plugins.sh DIR` builds the plugins into `DIR/usr/lib/positron-drive/dolphin`, the layout the AppImage has. To try a change without building an AppImage, run `APPDIR=DIR ~/.local/share/positron-drive/bin/positron-drive-control dolphin-sync` and restart Dolphin. It needs Qt 6 (Core, Gui, D-Bus, Widgets, Concurrent) and KDE Frameworks 6 KIO and KCoreAddons development files, `qmake6` (to find `moc`), `pkg-config` and a C++20 compiler; set `KF6_INCLUDE_DIR` if the KF6 headers are not in `/usr/include/KF6`.

## Testing

`./tests/badges.sh` builds the badge plugin and checks file, folder and drive badges from a fake cache and saved listings, and how it reads the changed folders. `./tests/dolphin.sh` checks the controller side (state, install, update, removal, cleanup of the old setup, the Places entry and its hiding, pin, unpin and release). `./tests/pin-cache.sh /path/to/rclone-protondrive` checks the rclone side of pinning, and `./tests/language-rule.sh` the plugin's language rule. The plugins in Dolphin are checked by hand: see [Testing](testing.md#manual-release-checklist).

# Dolphin integration

An optional add-on for **KDE Plasma 6 / Dolphin** that shows how much of each file in `~/ProtonDrive` is in the local cache and lets you keep files in the cache. It is not part of the AppImage: you build and install it from a checkout of this repository.

## What it adds

| Feature | Details |
| --- | --- |
| **Badges** | A filled green check on files whose whole content is in the VFS cache, and a white check with a green outline on files that are only partly cached or not cached. Folders get no badge. Badges appear only while `~/ProtonDrive` is mounted by this app. |
| **Keep in cache** (*Manter no cache*) switch | Checked while the file is pinned. Turning it on downloads the whole file and pins it, so rclone's automatic cleanup never removes it, even after a remount. Turning it off unpins it and the file goes back to the normal cleanup rules. |

The switch appears in the context menu of a **single regular file** under `~/ProtonDrive`. Desktop notifications report progress and the result. Labels and notifications follow the app's [language setting](user-guide.md#6-language), read each time a menu opens. Turn the switch off before using **Free cached space** on a pinned file. Pins follow files renamed or moved inside the mount, and are dropped when the file is deleted through the mount.

## Install

Requirements: Qt 6 (Core, Widgets, Concurrent) and KDE Frameworks 6 KIO and KCoreAddons development files, `qmake6` (to find `moc`), `pkg-config`, a C++20 compiler, Python 3 and `notify-send`. On Arch-based systems that is roughly `qt6-base kio kcoreaddons libnotify python`.

```bash
./scripts/install-dolphin.sh
```

Set `KF6_INCLUDE_DIR` if your KF6 headers are not in `/usr/include/KF6`. Then close Dolphin and **reopen it from the application menu**.

The script installs, for the current user only:

| Path | What |
| --- | --- |
| `~/.local/share/positron-drive-dolphin/plugins/kf6/overlayicon/positron-drive-overlay.so` | Badge plugin |
| `~/.local/share/positron-drive-dolphin/plugins/kf6/kfileitemaction/positron-drive-offline-actions.so` | Context-menu plugin |
| `~/.local/share/positron-drive-dolphin/{complete,incomplete}.svg` | Badge images (plus a copy of `overlay.cpp`) |
| `~/.local/bin/positron-drive-pin` | Python helper that runs the pin and unpin requests |
| `~/.local/bin/dolphin-positron-drive` | Launcher that adds the plugin folder to `QT_PLUGIN_PATH` and runs `/usr/bin/dolphin` |
| `~/.local/share/applications/org.kde.dolphin.desktop` | A copy of Dolphin's desktop entry pointing at that launcher |

Because the plugins live outside the system plugin folders, Dolphin only loads them when started through the launcher, which is why it must be reopened from the menu. The script refuses to run if you already have a custom `org.kde.dolphin.desktop` that it did not create. Running it again rebuilds and replaces the plugins. It also removes an integration installed under the old name, Proton Drive Suite (`dolphin-protondrive`, `protondrive-dolphin-pin`, `~/.local/share/protondrive-dolphin`, and the Dolphin desktop entry pointing at the old launcher), so run it again after upgrading.

## How it works

**Badges** (`app/dolphin/overlay.cpp`, a `KOverlayIconPlugin`):

1. For each file Dolphin shows under `~/ProtonDrive`, it records the path and answers immediately with the last known badge.
2. In a background thread it checks `findmnt`: the mount must be `fuse.rclone` with source `positron-drive:`; otherwise no badge is shown. The mount ID is remembered so file sizes are re-read after a remount.
3. A file is **complete** when the data file in `cache/vfs/positron-drive/<path>` has the file's size, the metadata file in `cache/vfsMeta/positron-drive/<path>` reports the same `Size`, and its cached ranges (`Rs`) cover the file from start to end. Otherwise it is **incomplete**.
4. Known files are re-checked every 3 seconds and Dolphin is told when a badge changes. At most 4096 paths are tracked; the least recently shown one is dropped first.

It reads cache files directly and never calls rclone, so badges cost no network traffic. Set `POSITRON_DRIVE_CACHE_DIR` in Dolphin's environment to point it at a different cache directory.

**Switch** (`app/dolphin/offline-actions.cpp`, a `KAbstractFileItemActionPlugin`) reads the pin list `cache/vfsPins/positron-drive.json` when the menu opens to show the current state, and starts `positron-drive-pin pin|unpin PATH` as a detached process when toggled, so Dolphin never waits for a download.

**Helper** (`app/dolphin/positron-drive-pin`) checks that the path is a regular file under `~/ProtonDrive`, calls `vfs/pin-file` on the app's rc socket with a one-hour timeout, and checks that the answer's `pinned` matches the request. See [rclone patches](rclone-patches.md#vfspin-file) for what the call does.

## Troubleshooting

| Problem | Check |
| --- | --- |
| No badges or actions | Was Dolphin reopened from the menu (not from a terminal running `dolphin`)? Is `~/ProtonDrive` mounted by the app? `tr '\0' '\n' < /proc/$(pidof -s dolphin)/environ \| grep QT_PLUGIN_PATH` must include `positron-drive-dolphin/plugins`. |
| Build fails with missing headers | Install the KF6 KIO/KCoreAddons development packages or set `KF6_INCLUDE_DIR`. |
| *Could not update the cache* (*Não foi possível atualizar o cache*) | No connection, not enough disk space, the mount is not running, or the download took more than an hour. |
| A pinned file lost its badge after renaming | Pins follow the path. Pin it again under the new name. |

## Removal

```bash
rm -rf ~/.local/share/positron-drive-dolphin
rm -f ~/.local/bin/positron-drive-pin ~/.local/bin/dolphin-positron-drive
rm -f ~/.local/share/applications/org.kde.dolphin.desktop   # only if the installer created it
kbuildsycoca6
```

Turn **Keep in cache** off first if you want the cache to clean them up normally; otherwise the pins stay in `~/.local/share/positron-drive/cache/vfsPins/` and keep protecting those files.

## Testing

`./tests/pin-cache.sh /path/to/rclone-protondrive` checks the rclone side of pinning. The plugins themselves are checked by hand: see [Testing](testing.md#manual-release-checklist).

# Roadmap

Reliability and maintenance improvements, in priority order. Each item lists why it matters and roughly how big it is. Update the status when an item ships, and add new findings to [Known limitations](#known-limitations).

## Status

| # | Improvement | Status |
| --- | --- | --- |
| 1 | Offline use of cached and pinned files | Done (`1ffc0d0`) |
| 2 | Warn about pending uploads before unmounting | Done (`d4fc4b3`) |
| 3 | Service problems in the tray, with notifications | Done (`5a4312e`) |
| 4 | Disk space limits for the cache | Planned |
| 5 | Continuous integration | Planned |
| 6 | Session-wide loading of the Dolphin plugins | Planned |
| 7 | Version information and updates | Planned |
| 8 | One check for the interface language rule | Planned |
| 9 | A "kept" badge in Dolphin | Planned |
| 10 | Quitting from the tray unmounts the drive | Planned |

## Done

### 1. Offline use of cached and pinned files

Before, files became unreachable (`EIO`) five minutes after the connection dropped, even when fully cached. Opening a file offline could also **delete its complete cached copy**, because the Proton Drive backend fetches the file hash over the network and rclone treated the missing hash as a change. Pinned files that changed on another device lost their cached copy and stayed incomplete.

`patches/vfs-offline.patch` keeps the last directory listing when a refresh fails, counts a fingerprint that only lacks the hash as unchanged, and adds a background task that downloads pinned files again when they changed on the remote. See [rclone patches § Offline behaviour](rclone-patches.md#offline-behaviour-vfs-offlinepatch). Tested by `tests/offline-cache.sh`, which cuts a real connection.

The pin patch was fixed in the same round (`7000e83`): pins now follow renames and moves, are dropped on delete, survive a corrupt pin file, and live at `cache/vfsPins/protondrive-suite.json`. Dolphin got a single **Keep in cache** switch.

### 2. Warn about pending uploads before unmounting

Unmounting with uploads pending used to happen silently; systemd gives rclone only 75 s to stop. The window and tray now show *Uploading N files…*, and turning the mount off asks *Keep mounted* / *Unmount anyway*. Pending changes are never lost: they stay in the cache and are uploaded at the next mount. See the controller's `unmount` exit code 5 in [Architecture](architecture.md#4-controller-reference).

### 3. Service problems in the tray, with notifications

The tray used to know only "mounted" and "unmounted". It now tells apart *no connection* (amber dot; the drive mounts by itself later), *session expired* (red dot; **Sign in and configure** recovers it) and other errors (red dot), and notifies when a problem appears, when the drive mounts again, and when it stops being mounted unexpectedly. See [Architecture § Service problems](architecture.md#service-problems).

## Planned

### 4. Disk space limits for the cache

**Why:** the mount runs with no cache size limit. Files are removed one hour after their last use, but pinned files are never removed, so a large pin or a burst of reads can fill the disk.

**Plan:** settings for `--vfs-cache-max-size` and `--vfs-cache-min-free-space`, stored in the suite's config and passed by `control serve`. Show the cache size in the settings window. Pinned files keep their protection; pinning should refuse when it would break the limit. **Effort:** small.

### 5. Continuous integration

**Why:** every check runs by hand today, and the rclone patches can silently stop applying to a new release.

**Plan:** a GitHub Actions workflow with `bash -n` and shellcheck, the Qt tests offscreen, the controller tests, the patched rclone build with `go test ./vfs/...`, and the three FUSE tests. A weekly job checks whether the patches apply to the latest rclone release. **Effort:** medium.

### 6. Session-wide loading of the Dolphin plugins

**Why:** the plugins only load when Dolphin is started through the suite's own launcher. Dolphin opened from a terminal, `xdg-open` or another app shows no badges or switch.

**Plan:** set `QT_PLUGIN_PATH` for the whole session through `~/.config/environment.d/`, drop the custom Dolphin launcher, and add an uninstall script. **Effort:** small.

### 7. Version information and updates

**Why:** the desktop file has no version, so Gear Lever cannot show one (and appends a hash to the name unless integrated with `--replace`), and the app has no "About".

**Plan:** `X-AppImage-Version` in the desktop file, a version in the settings window and in `--versions`, and AppImage update information (zsync on GitHub Releases) so Gear Lever can update the app. Updates from a private repository need a token, so this may wait until the repository is public. **Effort:** small.

### 8. One check for the interface language rule

**Why:** the rule that picks the interface language is implemented four times (tray, controller, Dolphin plugin, Dolphin helper), and only two are tested.

**Plan:** one test that runs all four against the same table of settings and locale variables, or let the Dolphin parts ask the controller. **Effort:** small.

### 9. A "kept" badge in Dolphin

**Why:** Dolphin shows the same check for a pinned file and for a file that is only cached and will be removed after an hour.

**Plan:** a third badge for pinned files, read from the pin list the switch already uses. **Effort:** small.

### 10. Quitting from the tray unmounts the drive

**Why:** today **Quit tray** only closes the tray and leaves the drive mounted under systemd. A user who quits from the tray wants to close the app completely, and a drive that stays mounted with no visible app is surprising.

**Plan:**

- Rename the action to **Quit** (*Sair*).
- When the drive is mounted, ask first: quitting will unmount Proton Drive. The answers are **Quit and unmount** (*Sair e desmontar*) and **Cancel** (*Cancelar*).
- On **Quit and unmount**, run `control unmount`, then quit the tray. If uploads are pending (exit 5), show the existing *Keep mounted* / *Unmount anyway* question first; *Keep mounted* cancels the quit.
- If unmounting fails, keep the tray open and show the error instead of quitting.
- When the drive is not mounted, quit without asking.
- **Mount at login** is not changed: the drive still mounts at the next login when that switch is on.
- Closing the settings window keeps the tray running, as now. Logging out does not ask.
- Update the user guide, the tray tests and the manual checklist.

**Effort:** small.

## Known limitations

Found while working on the items above. Not planned yet.

- **The drive cannot be mounted offline.** The Proton Drive backend signs in when the mount starts, so after a reboot without a connection nothing is available. Fixing it needs an offline start mode in the backend.
- **Offline, only folders opened since the mount started are listed.** Listings are kept in memory, not on disk.
- **A session that expires while the drive is mounted is not detected.** rclone keeps the mount and individual operations fail; only a failing start is recognised as an expired session.
- **Problem detection reads rclone's log text** (*couldn't initialize a new proton drive instance*). Re-check it when updating rclone.
- **Pins of files deleted on another device stay in the pin list** until the file is deleted through the mount. The pin refresher never removes pins, so that a listing that looks empty because of an error cannot drop them.

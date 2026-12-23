# Roadmap

Reliability, maintenance and release work, in priority order. Each item lists why it matters and roughly how big it is. Update the status when an item ships, and add new findings to [Known limitations](#known-limitations).

## Status

| # | Improvement | Status |
| --- | --- | --- |
| 1 | Offline use of cached and pinned files | Done (`1ffc0d0`) |
| 2 | Warn about pending uploads before unmounting | Done (`d4fc4b3`) |
| 3 | Service problems in the tray, with notifications | Done (`5a4312e`) |
| 4 | Prepare for a public release (Proton's third-party rules) | Done (step 7 to repeat before each public release) |
| 5 | Disk space limits for the cache | Done |
| 6 | Continuous integration | Done |
| 7 | Dolphin integration installed by the app and loaded session-wide | Done |
| 8 | Version information and updates | Done; Gear Lever updated v0.4.0-rc5 to v0.4.0-rc6, and the installed app to v0.4.0-rc11 on 2026-12-23 |
| 9 | One check for the interface language rule | Done |
| 10 | A "kept" badge in Dolphin | Done |
| 11 | The drive is mounted only while the app is open | Done |
| 12 | Follow Proton's cryptographic model change | Done for v0.4.0 (`f2f3e28`: watched, users told). The upgrade waits for upstream and ships in a later version, **time-critical** (end of 2026 or early 2027) |
| 13 | Detect an expired session while mounted, without reading log text | Done |
| 14 | Clean up pins of files deleted on another device | Done |
| 15 | Keep folder listings on disk for offline use | Done |
| 16 | Mount without a connection | Done; checked with a real account and, in the tray, by the maintainer |
| 17 | Event-based sync | Drive events checked with a real account, also with v0.4.0-rc6. Listings kept 40 min. Batched events refresh present kept files. Only the 30 min round confirms absence. Upstream submission in progress |
| 18 | "Keep in cache" for several selected files in Dolphin | Done; checked by the maintainer in Dolphin with v0.4.0-rc6 |
| 19 | Cache badges on folders in Dolphin | Done; checked by the maintainer in Dolphin with v0.4.0-rc6 |
| 20 | One white in the app icon | Done |
| 21 | Mount state in the tray icon | Done |
| 22 | The app's icon for the drive in Dolphin | Done; checked by the maintainer in Dolphin with v0.4.0-rc7 |
| 23 | Refresh open Dolphin folders after Drive events | Done (v0.4.0-rc8); checked by the maintainer in Dolphin with v0.4.0-rc10 |
| 24 | Keep the drive out of Dolphin's Remote section | Done (v0.4.0-rc8); checked by the maintainer in Dolphin with v0.4.0-rc10 |
| 25 | "Keep in cache" shows its state for several kept files | Not reproduced on 2026-12-03; watching |
| 26 | Dolphin's context menu is slow the first time | Not reproduced on 2026-12-23 with rclone v1.76.1; watching |
| 27 | "Free cached space" in Dolphin, for temporary and kept files | Done (`c6bbbce`, `592be2e`); checked by the maintainer in Dolphin with v0.4.0-rc10 |
| 28 | Cache actions and badges in other Linux file managers | Distant future (maintainer, 2026-12-03) |
| 29 | Show a connection lost while the drive is mounted | Done (`047d98d`, `f300134`, `87abd8f`, `6a9dd9f`); checked by the maintainer with a test build on 2026-12-23. The drive stays writable and queues edits |

## Before the final v0.4.0

What is left after v0.4.0-rc11 (2026-12-23), in order:

1. **Use v0.4.0-rc11 for some days**, watching how it handles a lost connection (item 29), which is new in this release.
2. **Test the upgrade from v0.3.0** in a throwaway user (step 3 of the [manual checklist](testing.md#manual-release-checklist)). It needs a Proton sign-in and has not been done yet.
3. **Read Proton's third-party rules again** (step 7 of [item 4](#4-prepare-for-a-public-release)).
4. **Go through the manual checklist** with the final build, then follow the [release procedure](build.md#release-procedure).

These do not hold v0.4.0 back: Proton's cryptographic model change (item 12, time-critical, waits for upstream), the upstream submission of the Drive events patches (item 17), and the two Dolphin problems being watched (items 25 and 26).

## Done

### 1. Offline use of cached and pinned files

Before, files became unreachable (`EIO`) five minutes after the connection dropped, even when fully cached. Opening a file offline could also **delete its complete cached copy**, because the Proton Drive backend fetches the file hash over the network and rclone treated the missing hash as a change. Pinned files that changed on another device lost their cached copy and stayed incomplete.

`patches/vfs-offline.patch` keeps the last directory listing when a refresh fails, counts a fingerprint that only lacks the hash as unchanged, and adds a background task that downloads pinned files again when they changed on the remote. See [rclone patches § Offline behaviour](rclone-patches.md#offline-behaviour-vfs-offlinepatch). Tested by `tests/offline-cache.sh`, which cuts a real connection.

The pin patch was fixed in the same round (`7000e83`): pins now follow renames and moves, are dropped on delete, survive a corrupt pin file, and live at `cache/vfsPins/<remote>.json`. Dolphin got a single **Keep in cache** switch.

### 2. Warn about pending uploads before unmounting

Unmounting with uploads pending used to happen silently; systemd gives rclone only 75 s to stop. The window and tray now show *Uploading N files…*, and turning the mount off asks *Keep mounted* / *Unmount anyway*. Pending changes are never lost: they stay in the cache and are uploaded at the next mount. See the controller's `unmount` exit code 5 in [Architecture](architecture.md#4-controller-reference).

### 3. Service problems in the tray, with notifications

The tray used to know only "mounted" and "unmounted". It now tells apart *no connection* (amber dot; the drive mounts by itself later), *session expired* (red dot; **Sign in and configure** recovers it) and other errors (red dot), and notifies when a problem appears, when the drive mounts again, and when it stops being mounted unexpectedly. See [Architecture § Service problems](architecture.md#service-problems).

### 6. Continuous integration

Pushes and pull requests run the syntax, desktop entry, controller, Qt, interface language, patched rclone and FUSE checks. A weekly and manually triggered workflow checks whether the patches apply to the latest rclone release. The push checks first passed on GitHub on 2026-11-30. See [Testing](testing.md#continuous-integration).

## Planned

### 4. Prepare for a public release

**Top priority: do this before the repository is made public.**

**Why:** Proton allows personal, non-commercial projects that use Proton Drive, under the [usage guidelines for personal projects](https://github.com/ProtonDriveApps/sdk#usage-guidelines-for-personal-projects). Read as of 2026-11-29, they require among other things: *"Your application must not use Proton logos, trademarks, or design elements. It must be clearly distinguishable as an unofficial, third-party product."* The app was named after Proton's mark and its icon used Proton's purple palette. Breaking the rules may get the app *"limited or blocked from accessing Proton services"*. This is a technical reading, not legal advice.

**Plan:**

1. **New name: Positron Drive** (chosen by the maintainer on 2026-11-29). **Done** (`813a987`), together with a green icon (the maintainer's choice on 2026-11-30), and the maintainer renamed the GitHub repository (2026-11-30). The controller's `migrate` command moves existing installs, guarded by `tests/migration.sh`. The app and its identifiers now use the new name; only the migration still recognises the old ones.

   Text may still say what the app works with ("for Proton Drive"); the product name may not use Proton's mark. The mount point stays `~/ProtonDrive` (maintainer's decision, 2026-11-29): it names the service the files come from, not the app, so existing users, shortcuts and the Dolphin integration keep working. Migrate existing installs on first run: stop and disable the old unit, move the data directory (rclone config, cache, pins) and the language setting, rename the remote in the rclone config and the cache directories that carry its name, and remove the old unit file. Posit PBC publishes a code editor called *Positron*. The README and the AppImage guide must say, next to the Proton notice: *Positron Drive is an independent project. It is not affiliated with, endorsed by or related to Posit PBC or its Positron code editor.*
2. **Icon away from Proton's identity.** **Done**: an original icon (a positron's spiral track, chosen by the maintainer on 2026-11-30) replaces the recoloured rclone mark, whose terms allowed it only as an unclear mix of an MIT repository and trademark claims on forum.rclone.org.
3. **Identify the app to Proton.** **Done**: `serve` writes `app_version` to the remote in `rclone.conf` (an environment variable, the first attempt, made rclone rename the mount `positron-drive{hash}:`), guarded by `tests/mount-recovery.sh`. Set rclone's `app_version` to `external-drive-positron_drive@<version>-stable` in the remote the app configures. Today rclone falls back to `external-drive-rclone@1.0.0-stable` because the build's version suffix is not semver-compatible: valid, but it does not name this app.
4. **Third-party notice in the app.** **Done**. Next to **Sign in and configure**, and in the README, state: *This is a third-party application not officially supported by Proton.* (*Este é um aplicativo de terceiros, sem suporte oficial do Proton.*)
5. **Gentler API use.** **Done**: the pin refresher runs every 30 min (`--vfs-pin-refresh-interval`), and [Architecture § Proton Drive API use](architecture.md#proton-drive-api-use) documents what the app asks Proton for. The guidelines ask not to poll the API or traverse the file tree often. Directory listings are refreshed when used after `--dir-cache-time` (5 min), and the pin refresher (item 1) re-checks the folders of pinned files every 5 min. Make the refresher interval longer (for example 30 min, configurable) and document the API use. Revisit when rclone's Proton Drive backend supports change events.
6. **Licences.** **Done.** Reviewed on 2026-11-30 against the AppImage built from `0cf12e0`:
   - **Official `proton-drive` CLI 0.9.0:** MIT, *Copyright (c) 2025-2026 Proton AG* (`cli/v0.9.0/LICENSE.md`, the file the build ships). Redistributing the unmodified binary is allowed with that notice, which the AppImage includes. The SDK README adds that access to Proton's service stays under Proton's terms.
   - **Community wrapper:** GPLv3 (*Copyright (C) 2025 donniedice*; GitHub shows "Other" because the header was edited). The AppImage ships the licence and the corresponding source (`protondrive-source.tar.gz`), which GPLv3 §6 asks for. It is a separate program run by the controller, so the rest of the AppImage does not become GPLv3.
   - **rclone:** MIT, *Copyright (C) 2012 by Nick Craig-Wood*. The notice is shipped as `usr/share/licenses/rclone.txt`, and the patches as source.
   - **Icon:** original artwork since `afa90a1`; nothing to credit.
   - **Project licence and Go module notices** (decided by the maintainer on 2026-11-30): `LICENSE` is now the project's own MIT licence (*Copyright (c) 2026 Thiago de Assis*); the build ships rclone's `COPYING` as its notice, and `scripts/go-licenses.sh` copies the notices of the Go standard library and of every module linked into `rclone-protondrive` (237) and `protondrive`, failing if one has none. **Done.**
7. **Re-read the guidelines and Proton's terms.** **Done** on 2026-12-01, against the SDK README at commit `792634361d` (2026-11-30) and the Terms of Service last modified on 2026-11-05. The app meets the operational and product requirements (official endpoints, an `x-pm-appversion` in the required shape, no Proton branding, the third-party notice where credentials are asked for, caching and backoff), and the terms allow automated access that stays indistinguishable from a normal client. Findings: release candidates identified as `-stable` (fixed: the controller has a `channel`, `beta` until a final release); there is no event-based sync, and Proton's cryptographic model change will need new rclone and CLI versions (see [Known limitations](#known-limitations)); and the guidelines cover personal, non-commercial projects: the Ko-fi link stays, as the maintainer decided on 2026-12-01 that it asks for voluntary donations, with no paid features or anything sold. Re-read them again right before each public release.

**Effort:** medium (the rename and its migration are most of it).

### 5. Disk space limits for the cache

**Done**: a **Cache limit** list in the window and the fallback menu (no limit by default; the maintainer's choice on 2026-11-30), 5 GiB of free disk space always kept, the cache use shown while mounted, and pinning refused past the limit. See [Architecture § Cache limits](architecture.md#cache-limits).

**Why:** the mount runs with no cache size limit. Files are removed one hour after their last use, but pinned files are never removed, so a large pin or a burst of reads can fill the disk.

**Plan:** settings for `--vfs-cache-max-size` and `--vfs-cache-min-free-space`, stored in the app's config and passed by `control serve`. Show the cache size in the settings window. Pinned files keep their protection; pinning should refuse when it would break the limit. **Effort:** small.

### 7. Dolphin integration installed by the app and loaded session-wide

**Done** (build dependency approved by the maintainer on 2026-11-30): the AppImage carries the plugins (`scripts/build-dolphin-plugins.sh`), `control dolphin-sync` installs them at every start, `environment.d` loads them in every Dolphin, `control pin`/`unpin` replace the Python helper, and the window has a **Dolphin integration** switch. `scripts/install-dolphin.sh` is retired; its old setup is removed when it is ours. Guarded by `tests/dolphin.sh`, `tests/language-rule.sh` and `tests/settings-toggle.cpp`. See [Dolphin integration](dolphin-integration.md).

**Why:** the integration is installed separately, by running `scripts/install-dolphin.sh` from a checkout, which compiles the plugins on the user's machine and needs a compiler, KF6 development headers and `qmake6`. Most users cannot do that. It is also not updated with the app: after the rename to Positron Drive (2026-11-30), the old plugins kept looking for the old mount and cache and showed no badges until the script was run again. And the plugins only load when Dolphin is started through the app's own launcher. Dolphin opened from a terminal, `xdg-open` or another app shows no badges or switch.

**Plan:**

- **Ship the plugins in the AppImage.** `scripts/build-appimage.sh` compiles the overlay and context-menu plugins against the build host's Qt 6 and KF6, as it already does for the tray, and puts them in the AppDir. Like the tray, they then need a host Qt and KF6 at least as new as the build host's, so build on the oldest base to support. This adds the KF6 KIO and KCoreAddons development files as a **build dependency** (needs the maintainer's approval, and an entry in `docs/build.md`).
- **`AppRun` installs and updates them** on every launch when Dolphin is present, into `~/.local/share/positron-drive/dolphin/`, with the usual `.name.new` and `mv -fT` pattern, so they always match the installed app. Plugin changes take effect when Dolphin restarts.
- **Session-wide loading.** Write `QT_PLUGIN_PATH` for the whole session to `~/.config/environment.d/positron-drive.conf` and drop the custom Dolphin launcher and desktop entry (`dolphin-positron-drive`, `org.kde.dolphin.desktop`), removing those left by `install-dolphin.sh`. The first install needs one log out and back in; say so in the window.
- **Pin through the controller.** Add `control pin FILE` and `control unpin FILE`, and have the context-menu plugin call them instead of the Python helper. This drops the Python dependency and the one exception to "only the controller does work". Keep the helper's messages and notifications, in both languages.
- **The user decides.** A **Dolphin integration** switch (*Integração com o Dolphin*) in the settings window, on by default when Dolphin is installed. Off removes the plugins and the `environment.d` file. Without Dolphin the switch is hidden.
- **Retire `scripts/install-dolphin.sh`**, or keep it only for development, and update `docs/dolphin-integration.md`, the user guide, the architecture and the manual checklist (badges appear in Dolphin opened from a terminal after one re-login; turning the switch off removes them).

**Effort:** medium.

### 8. Version information and updates

**Done.** The AppImage desktop entry carries `X-AppImage-Version`, the Qt and fallback About boxes show the version, and `--versions` prints it first. All use the release version set in the controller.

**Done** (updates): the build embeds update information (`gh-releases-zsync|Frerol|positron-drive|latest|PositronDrive-*x86_64.AppImage.zsync`) and writes the `.zsync` with the zsyncmake bundled in the pinned appimagetool (checked on 2026-11-30 with a test AppImage; no new tool), and the release procedure attaches it. **Checked** on 2026-12-02: the maintainer updated v0.4.0-rc5 to v0.4.0-rc6 through Gear Lever.

### 9. One check for the interface language rule

**Done.** `tests/language-rule.sh` runs the same saved-choice and locale cases against the tray, controller, Dolphin actions plugin and pin helper.

### 10. A "kept" badge in Dolphin

**Done** (design chosen by the maintainer on 2026-11-30): a complete file now shows the green check only when it is pinned (*kept*), and an amber clock when it is only cached for now (*temporary*); partly cached files keep the outline check. Guarded by `tests/badges.sh`.

**Why:** Dolphin shows the same check for a pinned file and for a file that is only cached and will be removed after an hour.

**Plan:** a third badge for pinned files, read from the pin list the switch already uses. **Effort:** small.

### 11. The drive is mounted only while the app is open

**Done**: the app runs in `positron-drive-app.scope`, the mount unit is bound to it, **Quit** asks and unmounts, **Mount at login** became **Open at login** (an autostart entry), and earlier enabled units are converted. Guarded by `tests/app-lifetime.sh` and `tests/settings-toggle.cpp`; the binding was checked with transient units on the maintainer's machine (`kill -9` on the scope stops the bound service; the service cannot start without the scope). See [Architecture](architecture.md#tray-process-apptraycpp).

**Why:** today systemd keeps the drive mounted on its own: quitting the tray, closing the window or killing the app leaves it mounted, with no visible app. The mount should last exactly as long as Positron Drive is open, however the app ends: **Quit** in the tray, closing the window when there is no tray, logging out, or the process being killed (for example from the system monitor, even with `SIGKILL`).

**Plan:**

- **Tie the mount to the app process with systemd.** `AppRun` re-runs itself inside a transient scope, `systemd-run --user --scope --unit=positron-drive-app`, which holds the tray (or the KDialog/Zenity menu). The mount unit gets `BindsTo=positron-drive-app.scope` and `After=positron-drive-app.scope`. Verified on the maintainer's machine with transient units: killing the scope's process with `kill -9` makes systemd stop the bound service at once, and the service cannot be started while the scope does not exist. systemd stops rclone with `SIGTERM`, so it unmounts cleanly; a crash of rclone itself is still recovered by `control serve`.
- **One instance.** The scope name is unique: a second launch that cannot create it shows the running app's window instead of starting another (this replaces the tray's lock file).
- **Quit from the tray.** Rename **Quit tray** to **Quit** (*Sair*). When the drive is mounted, ask first that quitting unmounts the drive: **Quit and unmount** (*Sair e desmontar*) or **Cancel** (*Cancelar*). With uploads pending, show the item 2 question first; *Keep mounted* cancels the quit. If unmounting fails, keep the app open and show the error. When the drive is not mounted, quit without asking.
- **Ending without asking.** Killing the app, logging out or shutting down cannot ask; the drive is unmounted anyway and pending uploads resume at the next mount, as they do today.
- **Mount at login becomes Open at login** (*Abrir ao iniciar a sessão*). The unit can no longer start by itself, so the switch installs an XDG autostart entry (`~/.config/autostart/positron-drive.desktop`) that starts the AppImage (its path from `$APPIMAGE`) with `--autostart`: the app opens in the tray without showing the window and mounts the drive. The unit loses its `[Install]` section; on first run, the new version disables a unit enabled by older versions and turns the switch on instead, so users keep mounting at login.
- **Opening the app does not mount by itself**, except with `--autostart`. The controller's `mount` fails with a clear message when the app is not running.
- **Without a system tray** the window is the app: closing it asks the same question and unmounts.
- **Docs and tests:** update the user guide, architecture (lifetime of the mount, autostart), the `status`/`auto-on`/`auto-off` descriptions, the settings test (quit question, autostart switch) and the manual checklist (kill the app from the system monitor and check that `~/ProtonDrive` is unmounted).

**Effort:** medium. It changes the lifetime model described in [Architecture](architecture.md) ("the mount outlives the UI").

### 12. Follow Proton's cryptographic model change

**Why:** Proton plans a new cryptographic model for the end of 2026 or early 2027 (the date may shift). Clients that only implement the current model will stop working until they are upgraded. The drive depends on two of them: rclone's Proton Drive backend (`go-proton-api`, `Proton-API-Bridge`) for the mount, and the official CLI 0.9.0 for signing in.

**Plan:**

- **Watch.** **Done**: [`proton-upstream.yml`](../.github/workflows/proton-upstream.yml) runs every Monday and fails (and so notifies the maintainer) when the *Current Status* section of the SDK README differs from `.github/proton/sdk-current-status.md` or a CLI newer than the pinned one is tagged (`cli/vX.Y.Z`). See [Testing](testing.md#continuous-integration). Record the date and migration notes here when Proton publishes them.
  - **2026-12-01:** the section (SDK commit `792634361d`, 2026-11-30) still says *end of 2026/early 2027*, an estimate that may shift, with no migration steps yet. The latest CLI is 0.9.0, the pinned one. rclone v1.76.0 (2026-11-06) is the latest rclone release, and its Proton Drive backend has had only maintenance commits since August 2026.
  - **2026-12-23:** the pin moved to rclone v1.76.1 (2026-12-09), a maintenance and security release. It keeps the same `go-proton-api` and `Proton-API-Bridge` versions and does not add the new model.
- **Upgrade as soon as upstream does.** When rclone releases a backend for the new model, update `rclone_version`/`rclone_commit`, port the patches (`docs/rclone-patches.md` § porting; the two backend patches and the module patches will need the most care), and update the CLI and its checksum. Check that the wrapper's `configure --from-proton-cli-session` still reads the CLI's session; if not, update `wrapper_commit` or the controller's sign-in.
- **Prepare users.** **Started**: the README and the user guide (§9) ask users to keep the app up to date because versions that predate the change stop working. When the upgrade exists, name the first version that works with the new model and Proton's date there, and release it early, so Gear Lever offers it in time.
- **If rclone lags:** consider contributing the backend change upstream; there is no safe way to keep the old model working after Proton's switch.

**Effort:** medium for the app (pin update and patch port); depends on upstream timing.

### 13. Detect an expired session while mounted, without reading log text

**Done.** The Proton Drive backend publishes its startup result and session rejections in the private runtime state file. The controller recognizes an expired session even while the drive is mounted. Journal matching remains a fallback for rclone builds without state reporting. See [Service problems](architecture.md#service-problems).

### 14. Clean up pins of files deleted on another device

**Why:** when a kept file is deleted on another device, its pin stays in the pin list for good: the pin refresher never removes pins, so that a listing that only looks empty because of an error cannot drop them. The pin keeps protecting nothing, and the list grows.

**Done:** the pin refresher checks apparently missing paths against fresh backend listings. Three confirmed absences let normal cache cleanup reclaim the copy. A successful ancestor listing must confirm a missing folder. Errors leave the count and pin intact, and a restart clears the in-memory count. See [Offline behaviour](rclone-patches.md#offline-behaviour-vfs-offlinepatch).

### 15. Keep folder listings on disk for offline use

**Why:** offline, only folders opened since the mount started are listed, because listings are kept in memory. After a remount without a connection (once item 16 exists) or a restart of rclone, kept files in unopened folders cannot be reached by browsing.

**Done.** The VFS saves successful folder listings under the cache and uses them after a failed remote listing if there is no listing in memory. Pinning and the pin refresher fill in the ancestors of kept files. Snapshots follow moves and deletes through the mount. An offline edit survives a restart and looks up the live object again before upload. See [Saved folder listings](rclone-patches.md#saved-folder-listings).

### 16. Mount without a connection

**Why:** the Proton Drive backend signs in when the mount starts, so after a reboot without a connection the drive does not mount at all, even when its files are kept in the cache.

**Plan:** with a saved session, let the backend start without reaching Proton: defer the sign-in and the root lookup to the first remote request, which fails while offline and is retried later, keeping the saved session (as `protondrive-keep-session.patch` does). With item 15, the mount then lists and opens kept files offline, and reconnects by itself. The tray shows `offline` meanwhile. Needs items 13 and 15 first, and care that nothing is uploaded or deleted against a half-started backend. **Effort:** large.

**Done** (2026-12-02): the maintainer chose on 2026-12-02 that the drive is **read-only** until it connects, so nothing is queued against a backend that has not signed in. With `POSITRON_DRIVE_OFFLINE_START=1` (set by `control serve`) and a saved session, a startup that cannot reach Proton returns an unconnected backend that refuses every operation, and the VFS refuses changes with `EROFS` while serving saved listings and cached files ([rclone patches § Starting without a connection](rclone-patches.md#starting-without-a-connection)). The backend retries with the saved session (15 s, doubling up to 2 min), then reports `ok`, notifies the root so everything listed while offline is refreshed, and the drive works normally without remounting; a rejected session reports `signin`. `status` reports `offline` while mounted this way, and the tray and fallback menu say that cached files open but changes are blocked, and announce when the connection is back. Tested with `TestOfflineStart`, `TestChangeNotifyWaitsForConnection`, `TestWritesBlockedUntilConnected`, `tests/offline-cache.sh` (the Proton Drive backend mounted through a proxy that refuses connections), `tests/service-state.sh` and `tests/settings-toggle.cpp`; none of them reaches Proton. **Checked with a real account** on 2026-12-02, with the maintainer's approval and the installed app closed: the patched rclone mounted the drive on a temporary folder with its own cache and the app's session, reaching Proton through a local proxy that was stopped to cut the connection. Offline it mounted at once and reported `offline`; the saved root listing and a kept file worked; creating, copying, appending, renaming and deleting files and folders failed with *Read-only file system*. With the proxy started again it connected at the next attempt (about 25 s later), reported `ok`, and creating and renaming a folder reached Proton without remounting. The saved session stayed valid. **Checked** by the maintainer on 2026-12-13 with a local build of `430c562`: opened without a network, the tray showed the *no connection* state and text with the amber icon, and after reconnecting it announced that the connection was back and turned green, without remounting.

### 17. Event-based sync

**Why:** Proton's guidelines ask clients to follow Drive events rather than poll. rclone's backend has no change notifications: the mount re-lists a folder when it is opened and its listing is older than 5 min, and the pin refresher checks the folders of kept files every 30 min. It never walks the tree, so the load is low, but it is polling.

**Plan:** implement `ChangeNotify` in the Proton Drive backend using the Drive events API that `go-proton-api` exposes, and contribute it to rclone. Then the VFS invalidates only changed folders: raise `--dir-cache-time` a lot, and let the pin refresher react to events while keeping its timer as a fallback. **Effort:** large.

**Done so far** (2026-12-01): `protondrive-change-notify.patch` and two module patches, as the maintainer chose on 2026-12-01 ([rclone patches § Change notifications](rclone-patches.md#change-notifications-protondrive-change-notifypatch-and-the-module-patches)). `Proton-API-Bridge` gives the backend no access to events, and a second client on the same session would refresh its tokens separately and could get the session rejected, so the Bridge is patched. `go-proton-api`'s drive event paging repeated the same page, so it is patched too. The mount now reads Drive events every minute and refreshes only the folders they name. Tested with `TestChangedDirs`, `TestDriveEventPaging`, `go test ./vfs/...` and the FUSE tests; none of them reaches Proton.

**Implementation and upstream submission:**

1. **Check with a real account.** **Done** on 2026-12-01 with the maintainer's account, the installed app closed (two rclone processes on one session would refresh its tokens separately): the patched rclone from `b363ad6` mounted on a temporary folder with its own cache and `-vv`, while the maintainer changed a test folder on the web. A new folder with files, a file renamed, a new subfolder, a file moved into it, a file replaced by a new version (the mount then read the new content), a folder renamed, a file deleted and the folder deleted each showed up at the next one-minute poll (*invalidating directory cache* for the right folders), with no event errors in the log, and the saved session stayed intact.
2. Raise `--dir-cache-time` in `control serve`. **Done**: 40 min (the maintainer's choice on 2026-12-01, between 30 min and 1 h). If events stop working, a change made elsewhere shows up within 40 min instead of 5 min; free space is also refreshed at most every 40 min.
3. **Done.** The offline VFS patch batches notifications for two seconds and refreshes present kept files. Directory events cover subfolders, file events cover the immediate parent, and a root event covers every pin. Only the periodic 30-minute round confirms absence and changes the confirmation count. `TestPinRefreshChangeNotify` covers directory, file and root scope, batching, early refresh and confirmation count preservation. The patched v1.76.0 checkout passed `go test ./vfs/... ./backend/protondrive/`. The same regression test failed on the nested pin with the previous refresher. **Checked with a real account** on 2026-12-02 with v0.4.0-rc6: a file renamed on the web showed its new name in the mount, but a Dolphin window already showing that folder kept the old name until F5 (see item 23).
4. Offer the three patches upstream. **Started** on 2026-12-01 with the maintainer's approval, each marked as written with an AI assistant: [rclone/go-proton-api#14](https://github.com/rclone/go-proton-api/pull/14) (the paging fix; its contribution policy asks contributors to certify sole authorship, so the pull request says openly why that cannot be stated literally) and [rclone/Proton-API-Bridge#11](https://github.com/rclone/Proton-API-Bridge/pull/11) (the events methods). The rclone pull request waits until a Bridge release has these methods; before opening it, run rclone's `make quicktest` and the Proton Drive backend tests against a real remote, as its contribution guide asks. When upstream releases include the changes, drop the matching patches here.

### 18. "Keep in cache" for several selected files in Dolphin

**Why:** the Dolphin context menu offers *Keep in cache* only when exactly one file is selected (`app/dolphin/offline-actions.cpp` returns no action for any other selection), so keeping a set of files takes one click per file.

**Plan:**
- Show the action when every selected item is a regular file inside `~/ProtonDrive`; still show nothing for folders, symlinks or files outside the mount.
- Checked when all selected files are kept; choosing it then stops keeping them all. Otherwise unchecked, and choosing it keeps them all (files already kept stay kept). The pin list is read once for the whole selection, off Dolphin's UI thread as today.
- Accept several files in `control pin`/`unpin` (`pin [--notify] FILE...`) and start one detached process for the selection, so the controller stays the only place that does work. Pin the files one by one, stop at the first refusal by the cache size limit (exit **4**, files pinned before it stay pinned), and show one summary notification instead of one per file, in both languages. Update `docs/architecture.md` §4 and the user guides with the new usage.
- Tests: multi-file pin and unpin, including the limit refusal partway, in `tests/dolphin.sh` (mocked).

The wording of the summary notifications needs the maintainer's review. **Effort:** small.

**Done** (2026-12-02): as planned, plus a start notification for several files (*Downloading N files to keep them in the cache…*) and a stop at any error, not only the limit, with *Files processed: N of M.* The maintainer approved the wording. Checked with the mocked tests only. **Checked** by the maintainer in Dolphin with v0.4.0-rc6 on 2026-12-02.

### 19. Cache badges on folders in Dolphin

**Why:** Dolphin showed a cache badge only on files (`app/dolphin/overlay.cpp` hid every non-file), so a folder gave no hint of whether its content is available offline until it was opened.

**Plan:** the maintainer chose this rule on 2026-12-02. A folder shows the badge of the "worst" file inside it, subfolders included:
- **kept** when every file is kept;
- **temporary** when every file is fully cached and at least one is not kept;
- **partial** when any file is only partly cached or not cached at all;
- no badge when nothing inside it is in the cache or the pin list (for example a folder never opened), since the plugin cannot ask rclone or the network.

The plugin learns which files exist from the cache, the pin list and the folder listings saved on disk (item 15), never through the mount. The walk runs in `QtConcurrent`, off Dolphin's UI thread, its result is kept per folder and refreshed in the same 3 s cycle as file badges. **Effort:** medium.

**Done** (2026-12-02): as planned, with folder cases in `tests/badges.sh` (nested folders, mixed, partly cached, files known only from a saved listing, a pin without a cached copy, a size changed remotely). Checked with that test only. **Checked** by the maintainer in Dolphin with v0.4.0-rc6 on 2026-12-02.

### 20. One white in the app icon

**Why:** the colour icon (`app/positron-drive.svg`) uses two whites: the spiral is `#CDEFDD`, a slightly green white, and the circle with the plus sign is pure `#FFFFFF`. The maintainer asked on 2026-12-02 for the circle to use the same white as the spiral.

**Plan:** set the circle's fill to the spiral's `#CDEFDD`, keep the plus sign as it is, and check that it still stands out on the green background at the small sizes the build renders (16 and 22 px). The PNGs are rendered at build time, so only the SVG changes. The maintainer looks at the result before it is committed. **Effort:** small.

**Done** (2026-12-02): the circle uses `#CDEFDD`; the plus sign stays `#11704A`. The maintainer approved renders at 256, 48, 32, 22 and 16 px; at 16 and 22 px the circle stands out slightly less from the background but the plus stays legible.

### 21. Mount state in the tray icon

**Why:** the tray icon looks the same whether or not the drive is mounted; only problems add a dot. The maintainer asked on 2026-12-02 for the circle with the plus sign to show the state: a **green circle with a plus** while the drive is mounted, a **red circle with a minus** while it is not.

**Plan:** add mounted and unmounted variants of both monochrome tray icons (`positron-drive-tray-{light,dark}`), with the spiral in the colour scheme's tone and the circle in colour, rendered at the same sizes as today (the size list in `scripts/build-appimage.sh` and `appIcon()` stays one list). The tray switches between them from `control status`, as it already does for problems, and follows colour scheme changes. Tests: the icon chosen for mounted, unmounted, light and dark in `tests/settings-toggle.cpp`.

To decide with the maintainer before building it: how the problem dot (amber while offline, red for errors, drawn at the bottom right by `withBadge`) fits with a red circle at the top right, for example whether the circle alone shows offline (amber) and errors, and which green and red read well on light and dark panels. **Effort:** small to medium.

**Done** (2026-12-02): the maintainer chose on 2026-12-02 that the circle alone shows every state, with KDE Breeze's colours: green `#27AE60` with a plus while mounted, red `#DA4453` with a minus while unmounted, amber `#F67400` with a plus while offline, and red with an exclamation mark for an expired session or a failure; the problem dot is gone. `stateIcon` in `app/tray.cpp` paints the circle over the monochrome one of the tray PNGs at each size and cuts the mark out, so the SVG sources and the size list are unchanged. `tests/settings-toggle.cpp` checks the colour, the cut-out mark and the untouched spiral for every state at 22 and 44 px. The result matches the previews on light and dark panels the maintainer chose from.

### 22. The app's icon for the drive in Dolphin

**Why:** in Dolphin, `~/ProtonDrive` looks like any other folder. The maintainer asked on 2026-12-02 for an icon for the mounted drive, which may be the tray icon.

**Plan:** the icon cannot come from a `.directory` file in the folder: while mounted it would be read from, and uploaded to, Proton Drive. Two ways, to choose with the maintainer:
- **A Places entry**: the Dolphin integration (`control dolphin-sync`) adds *Positron Drive* to Dolphin's Places panel, pointing at `~/ProtonDrive` with the app's icon installed in the user's icon theme, and removes only its own entry when the integration is turned off. Its icon stays the same whatever the state.
- **A badge on the folder**: the overlay plugin, which already badges files inside the mount, also badges `~/ProtonDrive` itself with the tray's circle, green while mounted and red otherwise, wherever the folder appears.

Both stay within the Dolphin integration's rules (no rclone or network calls, nothing on Dolphin's UI thread, only our own files removed). **Effort:** small to medium.

**Done** (2026-12-02): the maintainer chose the badge on the folder, looking like the tray icon (a first version with the circle alone was turned down) and following the colour scheme as the tray does. The overlay plugin badges `~/ProtonDrive` itself with the tray icon on a rounded square, dark spiral on white in a light colour scheme and light spiral on dark in a dark one, with the circle in Breeze's colours (`app/dolphin/drive-{mounted,unmounted,offline,error}-{light,dark}.svg`): mounted, not mounted, mounted but offline, and mounted with an expired session. The plugin now links Qt Gui, which Dolphin already loads, to read the colour scheme; a scheme change shows on the next state change. Dolphin's Places panel shows no overlay badges, so, as the maintainer then chose, `control dolphin-sync` also adds a *Positron Drive* Places entry with the monochrome tray icon (`app/dolphin/positron-drive-place.svg`, installed in the user's hicolor theme with `ColorScheme-Text` so KDE recolours it): once, only into an existing `user-places.xbel`, never next to an entry for the folder the user made, and not again once the user removes it; turning the integration off removes only an entry that still has our icon, and the icon. It reads only `findmnt`, which it already used, and the backend's state file in the app's private runtime directory, in the same background refresh as the other badges. `tests/badges.sh` checks the badge through the plugin's refresh (no mount), for each state and in a dark colour scheme; `tests/dolphin.sh` checks the new files are installed and the Places entry (added once, not back after removal, removed on off, the user's own entries and the file's permissions kept). Previewed on a Breeze folder icon, then checked by the maintainer with v0.4.0-rc7 on 2026-12-02: the badge and the Places icon appeared once Dolphin was restarted, as a running Dolphin keeps the plugin it loaded.

Since 2026-12-02, at the maintainer's request, the Places entry is hidden while the drive is not mounted, so Dolphin does not offer an empty folder after the app is closed: the unit's `ExecStopPost` runs `control dolphin-place hide` and `serve` shows it again, with KDE's `IsHidden` flag so the entry keeps its position. An entry the user hid stays hidden. Tested in `tests/dolphin.sh` and `tests/app-lifetime.sh`; to look at in Dolphin with the next build.

### 23. Refresh open Dolphin folders after Drive events

**Why:** a change made on another device reaches the mount within about a minute (item 17), but a Dolphin window already showing that folder keeps the old view until F5 or until the folder is opened again: a FUSE mount gives Dolphin no file system notification for remote changes. Found with the maintainer's account on 2026-12-02 (a file renamed on the web). Clicking the old name then says the file does not exist. The maintainer chose on 2026-12-02 to leave it for now.

**Plan, if it becomes a nuisance:** when a Drive event marks a folder stale, the VFS appends its path to a file in the app's private runtime directory, with no extra network request. The Dolphin overlay plugin, which already runs inside Dolphin and links KIO, watches that file and emits `KDirNotify::emitFilesChanged` for each folder, so Dolphin and KDE's file dialogs reload it. Only with the Dolphin integration on; the tray stays without Qt D-Bus. Tests: a Go test of the paths written for an event, and a mocked test of the plugin's notification. **Effort:** medium.

**Done** (2026-12-02), as planned: `vfs-offline.patch` appends the folders change notifications report to `$XDG_RUNTIME_DIR/positron-drive/changed-dirs` (`POSITRON_DRIVE_CHANGED_DIRS`, set by `control serve`), NUL-terminated and restarted past 64 KiB; the overlay plugin reads it off the UI thread every two seconds and emits `KDirNotify::emitFilesAdded` for each folder and its parent. Tested with `TestChangedDirsFromChangeNotify`, `TestChangedDirsLimit`, the reader cases in `tests/badges.sh` (parents, bad paths, an incomplete record, a restarted file) and `tests/service-state.sh`. With the maintainer's account (app closed, a temporary mount): folders created through the mount were written to the file within about 10 s, and the plugin's code sent `FilesAdded` for a folder and its parent on the session bus (watched with `dbus-monitor`). **Checked** by the maintainer on 2026-12-13 with v0.4.0-rc10: an open Dolphin window reloaded after a change on the web.

### 24. Keep the drive out of Dolphin's Remote section

**Why:** KDE's Solid treats every `fuse.rclone` mount as a network share: the drive appeared a second time under *Remote* in Dolphin's Places panel, with a generic icon and an *Unmount* action that bypasses the app's warning about pending uploads, and every test mount left an entry in the user's places file. Found by the maintainer with v0.4.0-rc7 on 2026-12-02.

**Done** (2026-12-02), as the maintainer chose among hiding it by hand, hiding it from `dolphin-sync`, or a new FUSE type: `patches/mount-type.patch` makes `rclone mount` use `fuse.positron-rclone`, which Solid does not list (checked with `solid-hardware6 list`), while rclone's own mount check, which looks for "rclone" in the type, still passes. The Dolphin plugin accepts both types, so a mount an earlier version started keeps its badges. `tests/mount-cache.sh` checks the type. With the maintainer's approval, the dead entries earlier test mounts had left in the places file were removed. **Checked** by the maintainer on 2026-12-13 with v0.4.0-rc10: the drive no longer appears under *Remote*.

### 25. "Keep in cache" shows its state for several kept files

**Why:** found by the maintainer on 2026-12-03. With several kept files selected, Dolphin's context menu shows *Keep in cache* unchecked, so the only choice offered is to keep them again: there is no way to stop keeping a selection, although item 18 planned the action to be checked when every selected file is kept and to unpin them all when chosen.

**What the code does:** `app/dolphin/offline-actions.cpp` adds the action unchecked and disabled, reads the pin list with `allPinned` in `QtConcurrent`, and only then calls `setChecked` and `setEnabled` on an action that may already be in an open menu. The pin list format matches what the plugin expects (relative path → `true`, as in `overlay.cpp`). Candidate causes, to tell apart before changing anything:
- the late `setChecked` does not reach a menu Dolphin has already built or shown (the menu would then show the state when opened a second time, after the first read);
- one of the selected files is not in the pin list (a badge drawn from a stale cycle, or a file renamed on another device), so `allPinned` is right to return false;
- a path that differs between Dolphin and the pin list (for example a selection made through a symlinked path to the home folder).

**Plan:**
- Reproduce with the maintainer: select two or three kept files, open the menu, wait, close and open it again; compare with a single kept file. A small Qt test of `allPinned` (moved into a header shared with the test, as the overlay's inspection is) with a fake pin list and several paths, in `tests/badges.sh` or a new `tests/actions.sh`.
- If the late update is the cause, decide the state before the action reaches the menu: the pin list is a small file in the app's own data directory, never on the mount, so reading it with a bounded size (for example at most 1 MiB, otherwise treat as unknown) does not block Dolphin the way a FUSE read would. That needs the maintainer's approval as an exception to "file inspection runs in `QtConcurrent`" in AGENTS.md §7, which would be updated to say so. The alternative that keeps the rule: two plain actions, *Keep in cache* and *Stop keeping in cache*, shown according to the badges' last result.
- For a mixed selection (some kept, some not), keep today's behaviour: unchecked, and choosing it keeps them all. *Free cached space* (item 27) covers the other direction.

**Effort:** small, once the cause is known.

**Checked** (2026-12-03): asked to reproduce, the maintainer found the menu checked for several kept files. Not reproduced since, so nothing changes for now. If it happens again, note whether it was the first context menu since Dolphin started (item 26 makes that one slow, and the late update is the most likely cause) and whether it shows checked when opened a second time, then take the first fix above.

### 26. Dolphin's context menu is slow the first time

**Why:** found by the maintainer on 2026-12-03: the first right-click in Dolphin takes noticeably long to open the menu; later ones are fast.

**What may cause it**, to measure before changing anything:
- Dolphin loading every context-menu plugin and the service database on the first menu of a session. This happens in any folder and is not ours to fix; compare a first right-click in a local folder after starting Dolphin.
- MIME type detection by content: to choose which plugins and *Open with* entries apply, KIO needs the selected files' MIME types, and Qt reads the start of a file when its name does not decide the type (no extension, or an ambiguous one). On the mount, that read makes rclone download the file's first block from Proton Drive, which is slow, and leaves a *partial* badge on a file that was not cached. A file opened once stays fast, which would match "slow only the first time".
- Other plugins that inspect the selection or its folder (version control, KDE Connect, archive tools) and walk the FUSE mount.
- Our own plugin: `actions()` reads the language file on the UI thread (a local file, small) and starts the pin-list read in `QtConcurrent`; it should not wait on the mount, but a timing test confirms it.

**Plan:**
- With the maintainer: time the first menu in a local folder and in `~/ProtonDrive`, on a cached and on an uncached file, with and without our plugin (it can be disabled under *Configure Dolphin → Context Menu*, which leaves the installed app alone). Watch whether an uncached file gets a partial badge after the right-click, and, with the maintainer's consent, `strace -f -tt -T -e trace=openat,read -p $(pidof dolphin)` during the first right-click to see which files Dolphin reads and how long each read takes.
- If it is content-based MIME detection on the mount: a fix inside rclone or Dolphin is out of reach, so document it as a known limitation, and consider keeping the first block of recently listed small files on disk only if the measurement shows it is the main cost. If it is our plugin, move whatever waits to `QtConcurrent`. If it is Dolphin's first-menu start-up, record it in Known limitations as Dolphin's behaviour.

**Found** (2026-12-03, maintainer): it happens only in `~/ProtonDrive`, and an uncached file does not get a partial badge after the right-click, so neither Dolphin's first-menu start-up nor reading file content explains it. What remains is Dolphin, KIO or a plugin asking the mount for metadata on the first menu (file and folder information, extended attributes, free space, or the trash folder `~/ProtonDrive/.Trash-1000` that KIO looks for at the top of each mount), each answered by rclone, possibly after a request to Proton Drive; or our own plugin. Next: the timing with our plugin disabled, then `strace` (the `stat`, `statfs`, `getxattr` and `openat` calls on the mount, with their durations) during the first right-click, both with the maintainer, plus rclone's log for the same seconds. If one lookup on the mount is the cost, see whether rclone can answer it without the network (for example a missing `.Trash-1000` from the cached root listing).

**Effort:** small to measure; the fix depends on the result.

### 27. "Free cached space" in Dolphin, for temporary and kept files

**Why:** asked by the maintainer on 2026-12-03. Freeing a file's cached copy is only possible from the app's window or the fallback menu, one file at a time, and it refuses a kept file (exit **4**, *Turn off "Keep in cache" in Dolphin before freeing this file.*). To free space the user must stop keeping each file in Dolphin, then go to the app's window and free them one by one.

**Decided** (maintainer, 2026-12-03): the action uses the label the window has today, *Free cached space* / *Liberar espaço do cache*; it moves to Dolphin's context menu and leaves the window and the fallback menu; kept files are freed too and stop being kept, without asking.

**Plan:**
- Dolphin: a second context-menu action, *Free cached space*, next to *Keep in cache*, for the same selections (one or more regular files inside `~/ProtonDrive`). Enabled when at least one selected file has cached content, read from the cache folder in `QtConcurrent` as the badges are. The plugin starts one detached `release --notify` for the selection.
- Controller: `release [--notify] FILE...`, which frees kept files too. It goes on past a busy file (open or with an upload pending) and frees the others, then shows one summary notification (*N files freed; M in use, try again later*, wording to review), exit **3** if any was busy. Exit **4** of `release` goes away: update the contract in AGENTS.md §7, `docs/architecture.md` §4 and the release flow, the tray's and `AppRun`'s handling of it, and the tests that use it.
- rclone: unpinning and evicting must not be two separate requests, or a file found busy after its pin was dropped would end up neither kept nor freed. Add `unpin=true` to `vfs/evict-file` in `vfs-pin-file.patch` (which already sits on top of `vfs-evict-file.patch`): under `c.mu` and `item.mu`, check every in-use state first, and only then drop the pin and remove the cached copy; a busy file keeps its pin. Pin writes stay atomic and roll back on failure. Without `unpin=true`, `vfs/evict-file` keeps refusing a kept file. A Go test for kept-and-busy (pin kept, nothing removed), kept-and-idle (pin dropped, copy removed) and a failed pin write (nothing changed); `tests/pin-cache.sh` checks it on a FUSE mount. Update `docs/rclone-patches.md`.
- Window and fallback menu: remove the *Free cached space* button, its file chooser and their messages from `app/tray.cpp` and `app/AppRun` (both languages), and update the app's description (*…free or keep the cache one file at a time*) in both. `tests/settings-toggle.cpp` follows the window's new controls.
- Without the Dolphin integration (another desktop, or turned off), there is then no way to free one file by hand; files not kept are still removed one hour after their last use and by the cache limit. Kept files already need Dolphin. Say so in the user guides, as a known limitation.
- Tests: multi-file `release` with a kept file, a busy file and a file with no cached content in `tests/dolphin.sh` (mocked); the new strings in `tests/language-rule.sh`. Update `README.md`, `docs/user-guide.md` (the window's table and *Free cached space for one file*), `docs/appimage-guide.md` and `docs/dolphin-integration.md`.

**Done** (2026-12-13), as planned: `vfs/evict-file unpin=true` in `vfs-pin-file.patch` (`c6bbbce`, `TestRcEvictFileUnpin` and `tests/pin-cache.sh`), then the controller, the Dolphin action and the window (`592be2e`, `tests/dolphin.sh` and `tests/settings-toggle.cpp`). The controller part was drafted by DeepSeek through OpenCode and reviewed. A failed rclone call says *Could not free the cache. Check that the drive is mounted, then try again.* Checked with the Go, FUSE and mocked tests only. **Checked** by the maintainer on 2026-12-13 with v0.4.0-rc10 in Dolphin; the maintainer approved the new Portuguese messages.

**Still open:** whether folders are accepted too (freeing every cached file under a folder, found from the cache folder and the pin list rather than through the mount, as folder badges are). Files only until the maintainer asks for folders. **Effort:** medium (an rclone patch change, the controller, the plugin and the window).

### 28. Cache actions and badges in other Linux file managers

**Why:** *Keep in cache*, *Free cached space* (item 27) and the cache badges exist only in Dolphin. In GNOME Files (Nautilus), Nemo, Caja or Thunar the drive works, but a user cannot keep or free a file by hand nor see what is cached. The maintainer put this in the distant future on 2026-12-03.

**Plan, when it comes:** each integration stays a thin layer over the controller: actions start `control pin`/`unpin`/`release --notify` detached, badges read the cache folder and the pin list as the Dolphin plugin does, never through rclone or the network, and nothing blocks the file manager. What each offers, to check against its current version:
- Nautilus, Nemo and Caja: extensions in Python (`nautilus-python`, `nemo-python`, `caja-python`) can add menu items and emblems; Nemo and Caja also have simple action files for menu items alone. Whether current Nautilus still draws emblems needs checking.
- Thunar: custom actions (`uca.xml`) give menu items, without badges or a checked state.

Each one needs the maintainer's approval as a new runtime dependency (§7), installation and removal by the controller with the `.new` + `mv -fT` pattern, removal of only the files that are ours, both interface languages, mocked tests like `tests/dolphin.sh`, and a check by someone who uses that desktop, since the maintainer uses KDE. Start with the most used one, likely Nautilus. **Effort:** medium per file manager.

## Known limitations

Found while working on the items above. Each links to the item it belongs to, and stays listed while it applies.

- **Proton's cryptographic model change will stop the drive until rclone and the CLI follow.** See [item 12](#12-follow-protons-cryptographic-model-change).
- **Offline browsing requires a listing in memory or on disk.** Kept-file folders and their ancestors receive priority within the bounded listing cache. See [item 15](#15-keep-folder-listings-on-disk-for-offline-use).
- **A drive mounted without a connection is read-only until it reaches Proton Drive**, by the maintainer's choice, so nothing is queued against a backend that has not signed in. Changes saved before a restart are still uploaded once it connects. See [item 16](#16-mount-without-a-connection).
- **A running Dolphin keeps the plugins it loaded.** After an update that changes them, badges, the Places icon and reloads take effect once every Dolphin window is closed and Dolphin is opened again. See [item 7](#7-dolphin-integration-installed-by-the-app-and-loaded-session-wide).
- **Kept files fall back to the 30-minute refresh round when a folder notification is missed.** This includes changes made in folders the current mount has yet to list. See [item 17](#17-event-based-sync).

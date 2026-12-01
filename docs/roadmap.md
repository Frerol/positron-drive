# Roadmap

Reliability, maintenance and release work, in priority order. Each item lists why it matters and roughly how big it is. Update the status when an item ships, and add new findings to [Known limitations](#known-limitations).

## Status

| # | Improvement | Status |
| --- | --- | --- |
| 1 | Offline use of cached and pinned files | Done (`1ffc0d0`) |
| 2 | Warn about pending uploads before unmounting | Done (`d4fc4b3`) |
| 3 | Service problems in the tray, with notifications | Done (`5a4312e`) |
| 4 | **Prepare for a public release** (Proton's third-party rules) | Done (step 7 to repeat before each public release), **top priority** |
| 5 | Disk space limits for the cache | Done |
| 6 | Continuous integration | Done (first GitHub run pending) |
| 7 | Dolphin integration installed by the app and loaded session-wide | Done |
| 8 | Version information and updates | Done (updates untested until the repository is public) |
| 9 | One check for the interface language rule | Planned |
| 10 | A "kept" badge in Dolphin | Done |
| 11 | The drive is mounted only while the app is open | Done |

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

Pushes and pull requests run the syntax, desktop entry, controller, Qt, interface language, patched rclone and FUSE checks. A weekly and manually triggered workflow checks whether the four patches apply to the latest rclone release. The first GitHub run is pending. See [Testing](testing.md#continuous-integration).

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
7. **Re-read the guidelines and Proton's terms.** **Done** on 2026-12-01, against the SDK README at commit `792634361d` (2026-11-30) and the Terms of Service last modified on 2026-11-05. The app meets the operational and product requirements (official endpoints, an `x-pm-appversion` in the required shape, no Proton branding, the third-party notice where credentials are asked for, caching and backoff), and the terms allow automated access that stays indistinguishable from a normal client. Findings: release candidates identify as `-stable` (see [Open bugs](#open-bugs)); there is no event-based sync, and Proton's cryptographic model change will need new rclone and CLI versions (see [Known limitations](#known-limitations)); and the guidelines cover personal, non-commercial projects, so the Ko-fi link is for the maintainer to weigh (voluntary donations, no paid features). Re-read them again right before each public release.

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

**Done** (updates): the build embeds update information (`gh-releases-zsync|Frerol|positron-drive|latest|PositronDrive-*x86_64.AppImage.zsync`) and writes the `.zsync` with the zsyncmake bundled in the pinned appimagetool (checked on 2026-11-30 with a test AppImage; no new tool), and the release procedure attaches it. Gear Lever can only fetch it once the repository is public: check it at the first public release.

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

## Open bugs

Found while testing the v0.4.0 work and not fixed yet. Each is small; none loses data.

- **Quit does nothing while an action runs.** `Settings::requestQuit()` returns at once while mounting, unmounting or another action is in progress, so choosing **Quit** then has no effect and the user must choose it again. It should wait for the action and then quit (or ask). `app/tray.cpp`.
- **The window shows a generic error when mounting without the app's scope.** `control mount` refuses with *Open Positron Drive to mount the drive…* when `positron-drive-app.scope` is not active, but the window maps exit 1 to *The action failed. Check setup, FUSE and network access…*. It rarely happens, as the window only runs inside the scope (for example when the tray is started by hand during development). A distinct exit code would let the window show the real reason.
- **`tests/uploads.sh` fails in a deep folder.** It binds a Unix socket under the test's temporary directory; with a long `TMPDIR` (for example a worktree path) the path passes the 108-byte limit (*AF_UNIX path too long*). Create the socket in a short directory instead.
- **Release candidates identify as stable.** The controller always sends `external-drive-positron_drive@<version>-stable`, so v0.4.0-rc3 told Proton it was the stable 0.4.0. Proton's guidelines ask the value to represent the build accurately, with the `beta` or `alpha` channel for pre-releases. Make the channel part of the release step (for example a `channel=` line next to `version=`).
- **The fallback menu watches the AppImage runtime by PID.** In KDialog/Zenity mode, `AppRun` checks the runtime with `kill -0` every 2 s; if the PID were reused by another process, the menu would not notice that the runtime ended. The tray uses a pidfd and is not affected.

## Known limitations

Found while working on the items above. Not planned yet.

- **Proton's cryptographic model change will break the drive until rclone and the CLI follow.** Proton plans a new cryptographic model for the end of 2026 or early 2027 (the SDK README says the date may shift); clients that only implement the current one will not interoperate. rclone's Proton Drive backend (`go-proton-api`, `Proton-API-Bridge`) and the bundled official CLI 0.9.0 implement the current one. Watch the SDK README and rclone's releases, then update the pinned rclone (porting the patches) and the CLI.
- **No event-based sync.** Proton's guidelines ask clients to sync through Drive events rather than polling. rclone's backend has no change notifications, so the mount lists a folder when it is opened and its listing is older than 5 min, and the pin refresher checks the folders of kept files every 30 min; it never walks the tree. Using Drive events would need work in the backend.


- **The drive cannot be mounted offline.** The Proton Drive backend signs in when the mount starts, so after a reboot without a connection nothing is available. Fixing it needs an offline start mode in the backend.
- **Offline, only folders opened since the mount started are listed.** Listings are kept in memory, not on disk.
- **A session that expires while the drive is mounted is not detected.** rclone keeps the mount and individual operations fail; only a failing start is recognised as an expired session.
- **Problem detection reads rclone's log text** (*couldn't initialize a new proton drive instance*). Re-check it when updating rclone.
- **Pins of files deleted on another device stay in the pin list** until the file is deleted through the mount. The pin refresher never removes pins, so that a listing that looks empty because of an error cannot drop them.

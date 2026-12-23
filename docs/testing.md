# Testing

None of the automated tests need a Proton account or network access to Proton. They use local folders, mocks and an offscreen Qt platform.

## Automated tests

| Test | Covers | Needs | Run |
| --- | --- | --- | --- |
| `tests/mount-recovery.sh` | `control serve`: detaches a stale mount of this app before recreating the folder; refuses foreign and live mounts without touching them | Bash only (commands are mocked) | `./tests/mount-recovery.sh` |
| `tests/service-state.sh` | Controller: `none`/`offline`/`signin`/`failed` from the unit state and journal, `offline` while mounted read-only, `disconnected` while mounted without a connection, `POSITRON_DRIVE_OFFLINE_START` and `POSITRON_DRIVE_CHANGED_DIRS` passed by `serve` (the old changed-folders file cleared), and `login` stopping, signing in and restarting a failing mount | Bash only (commands are mocked) | `./tests/service-state.sh` |
| `tests/migration.sh` | Controller: `migrate` moves an installation made under the old name (data directory, remote in `rclone.conf`, cache folders and pin file, language setting, old unit file and controller), restores the unit's enabled and running state once the new unit exists, survives an interruption, detaches a stale old mount, and refuses with a live old mount or two installations | Bash only (commands are mocked) | `./tests/migration.sh` |
| `tests/uploads.sh` | Controller: pending-upload count in `status` and `unmount` refusing with exit 5 unless `--force` | Bash only (commands are mocked) | `./tests/uploads.sh` |
| `tests/settings-toggle.cpp` | Qt settings window against a fake controller: both switches, their independence, that a failed action puts the switch back to the real state, pending uploads shown and the unmount question (*Keep mounted* / *Unmount anyway*), problems shown and announced once, recovery and unexpected drops announced but not the user's own unmount, the read-only offline-start and writable dropped-connection messages and their separate recovery announcements, the language list (instant translation, saved file, system default, Portuguese locale fallback), the **Cache limit** list (follows the controller, a refused limit returns to the real one, a limit set elsewhere is shown) and the cache use line, the third-party notice, the **Dolphin integration** switch (hidden without Dolphin, follows the controller, relogin hint), the absence of a **Free cached space** button, quitting (at once when unmounted; asks when mounted; *Cancel*, *Keep mounted* and a failed unmount keep the app open; closing the window or Escape asks when there is no tray), the tray icon chosen for light and dark colour schemes, its state circle (colour, cut-out mark and untouched spiral for each state) (and the colour icon when the tray icons are missing), and the **About** button and box (version, translated notices and the Ko-fi link) | Qt 6 Widgets and Qt 6 Test | see below |
| `tests/cache-limit.sh` | Controller: `set-cache-limit` saving and validating the limit, refusing (exit 4) a limit below the kept files while mounted, `cache` output, and `serve` passing `--vfs-cache-min-free-space 5G` and `--vfs-cache-max-size` | Bash only (commands are mocked) | `./tests/cache-limit.sh` |
| `tests/language.sh` | Controller language rules: saved choice over locale, locale precedence, `set-language` and its validation, translated messages. Also checks the controller version and its format | Bash only | `./tests/language.sh` |
| `tests/language-rule.sh` | Shared interface language cases against the controller, tray and Dolphin actions plugin | Bash, C++20, Qt 6 Widgets, KF6 KIO and Core Addons | `./tests/language-rule.sh` |
| `tests/app-lifetime.sh` | The drive is mounted only while the app is open: the unit is bound to `positron-drive-app.scope` and has no `[Install]`, `mount` refuses without the scope, **Open at login** writes and removes the autostart entry (with Desktop Entry quoting), `status` reports it, `migrate` turns a unit enabled by an earlier build into the entry, and the unit hides the Places entry when it stops (`ExecStopPost`) | Bash only (commands are mocked) | `./tests/app-lifetime.sh` |
| `tests/app-processes.sh` | The real tray, offscreen: it ends when its parent `AppRun` is killed (`SIGKILL`) and when the AppImage runtime it watches ends, also when that runtime is gone before it starts. `AppRun` finds its own detached runtime among several copies, and the fallback menu's watcher ends with `AppRun` | C++20, Qt 6 Widgets, `pgrep` | `./tests/app-processes.sh` |
| `tests/dolphin.sh` | Controller: the Dolphin integration state (`absent`/`on`/`off`), installing and updating it from a fake AppImage with the `environment.d` file and the one-time relogin notice, turning it off, removing the old `install-dolphin.sh` setup only when it is ours, the Places entry (added once, not again after the user removed it, hidden and shown with `dolphin-place`, left hidden when the user hid it, removed with the integration, other places and the file's permissions kept), `pin`/`unpin` (rc call, notifications, cache limit exit 4, files outside the drive) and `release` (kept, busy and uncached files in one selection, summary notification and exit 3, all freed, a file outside the drive, no file, `--notify`) | Bash only (commands are mocked) | `./tests/dolphin.sh` |
| `tests/badges.sh` | Dolphin badge plugin, built from its source: a pinned complete file is *kept*, an unpinned complete file *temporary*, a partly cached, uncached or re-downloading pinned file *partial*, and folders reflect the least complete known descendant only when they contain cached or pinned files, the drive badge, and the folders to reload after Drive events (parents, bad paths, an incomplete record, a restarted file) | C++20, Qt 6 Core, Gui, D-Bus and Concurrent, KF6 KIO | `./tests/badges.sh` |
| `tests/mount-cache.sh` | `vfs/evict-file` on a real FUSE mount of a local folder (of FUSE type `fuse.positron-rclone`): selective eviction, mount stays the same, data is read again correctly, invalid paths rejected, open files and pending uploads reported busy and upload still completes | A patched `rclone-protondrive`, FUSE 3, Python 3 | `./tests/mount-cache.sh PATH/TO/rclone-protondrive` |
| `tests/offline-cache.sh` | `vfs-offline.patch` on a mount of an SFTP remote served by rclone on localhost, stopped to cut the connection: the original name and cached content survive a refused rename on the same mount, and saved listings and pinned files survive an offline remount, offline edits reach the server on reconnect, the cached copy survives a missing hash, changed small and large files are downloaded again once back online, and pins survive an outage but return to normal cleanup after confirmed remote deletion; then the Proton Drive backend, with a saved session and a proxy that refuses every connection, mounts read-only from a saved listing, refuses changes, reports `offline`, keeps the session and never tries a password login | Same as above | `./tests/offline-cache.sh PATH/TO/rclone-protondrive` |
| `tests/pin-cache.sh` | `vfs/pin-file`: pinned file survives age-based cleanup and a remount, eviction refuses it, unpinning restores cleanup, remote file untouched, pins follow file and folder renames and are dropped on delete, the pin file path, a corrupt pin file does not stop the mount, with `--vfs-cache-max-size` pinning past the limit is refused with the limit error and `vfs/stats` reports `bytesPinned`, and `vfs/evict-file unpin=true` leaves a kept file that is open alone and frees an idle one, pin and copy | Same as above | `./tests/pin-cache.sh PATH/TO/rclone-protondrive` |

If KF6 headers are unavailable, `SKIP_KF6=1 ./tests/language-rule.sh` explicitly opts out of the Dolphin plugin probe. The test reports the skip and checks the other two implementations.

Settings test:

```bash
c++ -std=c++20 -Wall -Wextra -fPIC -o /tmp/positron-drive-settings-test \
    tests/settings-toggle.cpp $(pkg-config --cflags --libs Qt6Widgets Qt6Test)
QT_QPA_PLATFORM=offscreen /tmp/positron-drive-settings-test && echo passed
```

The default build checks that About shows `dev`. Repeat the compile and run with `-DPOSITRON_DRIVE_VERSION='"9.8.7"'` to check that About shows the supplied version.

It includes `app/tray.cpp` directly (renaming its `main`). A non-zero exit code identifies the step that failed (see the `return` values in the test).

FUSE tests against the binary inside a built AppImage:

```bash
cd "$(mktemp -d)"
/path/to/PositronDrive-linux-x86_64.AppImage --appimage-extract >/dev/null
/path/to/repo/tests/mount-cache.sh "$PWD/squashfs-root/usr/bin/rclone-protondrive"
/path/to/repo/tests/pin-cache.sh "$PWD/squashfs-root/usr/bin/rclone-protondrive"
/path/to/repo/tests/offline-cache.sh "$PWD/squashfs-root/usr/bin/rclone-protondrive"
```

`scripts/update-rclone.sh vX.Y.Z --test-only` builds a patched rclone from a tag and runs the three FUSE tests. In a patched rclone tree, `go test ./vfs/...` runs rclone's own VFS tests plus `TestSameFingerprint`, `TestFileRenameFailedKeepsFile`, `TestRcEvictFileUnpin`, `TestPinRefreshRound`, `TestRecordPinRefresh`, `TestPinRefreshChangeNotify`, `TestRcPinFileOverLimit`, `TestWritesBlockedUntilConnected`, `TestChangedDirsFromChangeNotify`, `TestChangedDirsLimit` and the `TestSavedListing…` tests for snapshot persistence, fallback, namespace changes and writeback; `go test ./backend/protondrive/` adds `TestDropCachedCredentials`, `TestBackendState`, `TestWriteBackendState`, `TestDeAuthReportsSignin`, `TestOfflineStart`, `TestChangeNotifyWaitsForConnection`, `TestChangedDirs`, `TestConnectionWatch`, `TestConnectionWatchRoute`, `TestTransportDropsDeadConnection`, `TestOperationsFailWhileConnectionLost` and `TestLostConnectionEndsRequests`. In `third_party/go-proton-api`, `go test -run 'TestDriveEventPaging|TestVerificationToken' .` tests the module patches; `TestBlockVerifier` and `TestBlockEncrypt` in `third_party/Proton-API-Bridge` needs a module file that points at the patched `go-proton-api`, as the CI job does.

Shell scripts should also pass `bash -n`. The build script runs it on `AppRun` and the controller, and validates the desktop file with `desktop-file-validate`.

## Continuous integration

GitHub Actions runs [CI](../.github/workflows/ci.yml) on every push and pull request.

- Ubuntu 24.04 checks Bash syntax and the desktop entry and runs the eight mocked controller tests with `LANG=C`.
- An Arch Linux container provides Qt 6.5+ and KF6 development headers. It runs the settings test offscreen with and without version `0.0.0`, then runs the interface language probes of the controller, tray and Dolphin plugin, the badge test and the offscreen app-process lifetime test (`tests/app-processes.sh`), and builds the Dolphin plugins with `scripts/build-dolphin-plugins.sh`.
- An Ubuntu 24.04 VM runs the rclone job directly for access to `/dev/fuse`. It verifies the AppImage's rclone tag and commit, selects Go from that checkout's `go.mod`, applies the patches with `scripts/apply-rclone-patches.sh`, runs `go test ./vfs/... ./backend/protondrive/`, the patched `go-proton-api`'s `TestDriveEventPaging` and `TestVerificationToken` and the patched `Proton-API-Bridge`'s `TestBlockVerifier` and `TestBlockEncrypt` with the patched `go-proton-api` module replacement, builds rclone and runs the three FUSE tests.

The [latest rclone workflow](../.github/workflows/rclone-latest.yml) runs on Mondays at 05:23 UTC and can also be started manually. It runs `scripts/apply-rclone-patches.sh` on a temporary checkout of the latest GitHub release, so it also fails when that release requires other versions of the two patched modules. The first GitHub run is pending.

The [Proton announcements workflow](../.github/workflows/proton-upstream.yml) runs on Mondays at 05:41 UTC and can also be started manually. It runs `.github/workflows/check-proton-upstream.sh`, which fails when the *Current Status* section of the [Proton Drive SDK README](https://github.com/ProtonDriveApps/sdk#current-status) differs from `.github/proton/sdk-current-status.md`, or when a `cli/vX.Y.Z` tag newer than the CLI that `scripts/build-appimage.sh` downloads exists. That section is where Proton announces the date and migration steps of its cryptographic model change ([roadmap item 12](roadmap.md#12-follow-protons-cryptographic-model-change)). After reading a change, record it in the roadmap and copy the new section to the recorded file. For a run without network, set `PROTON_SDK_README` to a README file and `PROTON_CLI_TAGS` to a file of tags. The first GitHub run is pending.

## Writing tests

- A test guards behaviour a plausible change could break: the controller's state rules and exit codes, the switch/rollback logic, the busy and pin rules of the patches.
- A bug fix comes with a test that fails without the fix, when the bug can be reproduced without a Proton account.
- Mock external commands through `PATH` (as `mount-recovery.sh` does) or a fake controller (as `settings-toggle.cpp` does) rather than touching the real user session.
- Tests create everything in `mktemp -d` and clean up in an `EXIT` trap, unmounting FUSE first.

## Manual release checklist

Run in a test desktop profile or a throwaway user when possible: some steps change the session (logging out, autostart, the Dolphin integration). After installing the build under test, close every Dolphin window so it loads the new plugins.

**Package and updates**

1. `--appimage-extract-and-run --versions` prints the Positron Drive version first, then rclone `v1.76.1-positron-drive`, Proton CLI 0.9.0 and the wrapper help. `--appimage-updateinformation` prints `gh-releases-zsync|Frerol|positron-drive|latest|PositronDrive-*x86_64.AppImage.zsync`. `sha256sum -c` passes, and the `.zsync` is next to the AppImage.
2. With the previous release integrated in Gear Lever, publishing this one makes Gear Lever offer the update and apply it. Gear Lever shows the release version and an app name without an appended hash.
3. Upgrade from v0.3.0 (a throwaway user): with the old version signed in, mounted, its "mount at login" switch on, a kept file and Português (Brasil) chosen, quit it and launch the new AppImage. The drive mounts again at `~/ProtonDrive` without signing in, **Open at login** is on, the language is kept, the kept file is still kept, and the old data directory and unit file (named at the top of the `migrate` branch in `app/positron-drive-control`) are gone.

**Window, tray and lifetime**

4. Launch: the settings window opens with the colour **icon** in its decoration; the tray shows the spiral with its state circle, sharp at the tray's size. Switch the colour scheme between Breeze and Breeze Dark (System Settings → Colours & Themes): the spiral turns dark or light without restarting the app.
5. The circle shows the state: green with a plus while mounted, red with a minus while unmounted, amber without a connection (step 15), and red with an exclamation mark for an expired session when one can be produced.
6. Switch **Language** to Português (Brasil) and back: the window and the tray menu change at once. **About** in the window and in the tray menu shows the app version, the notices and the Ko-fi link, which opens in the browser.
7. Close the window: the tray stays; left-click reopens it; the menu status matches the real mount state. Launch the AppImage again: the window comes back and no second tray appears. With the drive unmounted, **Quit** ends the app at once. With it mounted, **Quit** asks; **Cancel** keeps everything, **Quit and unmount** unmounts and ends the app.
8. Start an action (for example mounting) and choose **Quit** while it runs: the app waits for the action, then quits as above.
9. Mount, open the system monitor and kill one of the app's processes with SIGKILL, in turn: the one named after the AppImage file (the runtime), `AppRun`, and `positron-drive-tray`. Each time, the tray icon disappears, `findmnt ~/ProtonDrive` prints nothing within seconds and `systemctl --user is-active positron-drive.service` says `inactive`.

**Drive, uploads and cache**

10. Sign in with an account you control: the success message appears. Mount, then open the folder from the window and from the tray.
11. Copy a large file into the drive: the window and tray show *Uploading 1 file…*, and the file appears on the web. Turning **Mount Proton Drive** off during the upload asks first; *Keep mounted* leaves it on. Repeat in the KDialog/Zenity menu (step 23).
12. The settings window and the KDialog/Zenity menu have no **Free cached space** item: freeing is only possible from Dolphin (step 17). A file that is not kept is still removed an hour after its last use and by the cache limit.
13. Set **Cache limit** to 5 GB while mounted: the message says it applies at the next mount; unmount and mount, then read large files until the cache passes 5 GB and check that the use line drops back under it within a few minutes. Keep files totalling more than the limit: the last one is refused at once with the limit message, without downloading. Set it back to **No limit**.
14. With no uploads pending, crash rclone (`systemctl --user kill --signal=SIGKILL positron-drive.service`): after about 10 s the service restarts and the mount recovers. Without `--signal=SIGKILL` rclone gets SIGTERM, which is a clean stop: the drive stays unmounted.

**Without a connection**

15. With the app closed, disconnect the network and launch it: the drive mounts read-only, the circle is amber, the window and tray say *no connection* and that changes are blocked; kept files open, and creating or editing a file fails with *Read-only file system*. Reconnect: within about two minutes the tray announces that the connection is back, and changes work again without remounting. Then disconnect with the drive mounted: within about 10 seconds the circle turns amber and a notification says so, folders opened before open in Dolphin without delay, and an edit to a kept file is accepted. Reconnect: the circle turns green, the tray announces it and the edit reaches the web.

**Dolphin**

16. With Dolphin installed, the window shows **Dolphin integration** on, with the relogin hint the first time. Log out and back in, then open `~/ProtonDrive` in Dolphin: reading a file whole turns its badge from the outline check to the amber clock, and **Keep in cache** turns it into the green check; folders show the least complete state of their files; `~/ProtonDrive` itself shows the tray icon with the state circle, dark or light with the colour scheme.
17. Select several files and turn **Keep in cache** on: a notification announces the download, a summary reports the result, and the switch is checked the next time the menu opens. Select a kept file, a temporarily cached one and one that is open: **Free cached space** frees the first two (the kept one stops being kept), leaves the open one's copy and pin, and shows one summary notification with both counts. With none busy, the summary reports all freed.
18. Places shows *Positron Drive* with the tray icon while the drive is mounted; **Quit** hides it and opening the app shows it again in the same position. The drive does not appear under *Remote*.
19. With a folder open in Dolphin, rename a file in it on the web: within about a minute the folder shows the new name without F5.
20. Change a kept file on the web: the new version is downloaded within about a minute and the badge returns to the green check.
21. Turn the integration off, log out and back in: no badges, no switch, no *Positron Drive* in Places, and `~/.local/share/positron-drive/dolphin` is gone. Turn it back on. A setup made by the old `install-dolphin.sh` (launcher in `~/.local/bin`) is removed at the first start.

**Other**

22. Toggle **Open at login** on and off and check that `~/.config/autostart/positron-drive.desktop` appears and disappears. With it on, log out and back in: the app opens in the tray without the window and the drive mounts.
23. Quit the app and start it with a tray that cannot start: `d=$(mktemp -d); printf '#!/bin/sh\nexec env -u QT_QPA_PLATFORM /usr/bin/kdialog "$@"\n' > "$d/kdialog"; chmod +x "$d/kdialog"; PATH="$d:$PATH" QT_QPA_PLATFORM=invalid ./PositronDrive-linux-x86_64.AppImage` (KDialog is a Qt program too, so the wrapper removes the invalid platform for it). The KDialog menu appears and works; closing it leaves no process of the app running. Its **About** box shows the same app version.
24. Clean up the test files on the drive.
25. Before a public release, re-read Proton's guidelines and terms ([roadmap item 4](roadmap.md#4-prepare-for-a-public-release), step 7).

Write down in the release notes which steps ran, on which distribution and desktop, and which did not.

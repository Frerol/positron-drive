# Testing

None of the automated tests need a Proton account or network access to Proton. They use local folders, mocks and an offscreen Qt platform.

## Automated tests

| Test | Covers | Needs | Run |
| --- | --- | --- | --- |
| `tests/mount-recovery.sh` | `control serve`: detaches a stale mount of this app before recreating the folder; refuses foreign and live mounts without touching them | Bash only (commands are mocked) | `./tests/mount-recovery.sh` |
| `tests/service-state.sh` | Controller: `none`/`offline`/`signin`/`failed` from the unit state and journal, `offline` while mounted read-only, `POSITRON_DRIVE_OFFLINE_START` passed by `serve`, and `login` stopping, signing in and restarting a failing mount | Bash only (commands are mocked) | `./tests/service-state.sh` |
| `tests/migration.sh` | Controller: `migrate` moves an installation made under the old name (data directory, remote in `rclone.conf`, cache folders and pin file, language setting, old unit file and controller), restores the unit's enabled and running state once the new unit exists, survives an interruption, detaches a stale old mount, and refuses with a live old mount or two installations | Bash only (commands are mocked) | `./tests/migration.sh` |
| `tests/uploads.sh` | Controller: pending-upload count in `status` and `unmount` refusing with exit 5 unless `--force` | Bash only (commands are mocked) | `./tests/uploads.sh` |
| `tests/settings-toggle.cpp` | Qt settings window against a fake controller: both switches, their independence, that a failed action puts the switch back to the real state, pending uploads shown and the unmount question (*Keep mounted* / *Unmount anyway*), problems shown and announced once, recovery and unexpected drops announced but not the user's own unmount, the read-only offline text and the announcement when the connection returns, the language list (instant translation, saved file, system default, Portuguese locale fallback), the **Cache limit** list (follows the controller, a refused limit returns to the real one, a limit set elsewhere is shown) and the cache use line, the third-party notice, the **Dolphin integration** switch (hidden without Dolphin, follows the controller, relogin hint), quitting (at once when unmounted; asks when mounted; *Cancel*, *Keep mounted* and a failed unmount keep the app open; closing the window or Escape asks when there is no tray), the tray icon chosen for light and dark colour schemes, its state circle (colour, cut-out mark and untouched spiral for each state) (and the colour icon when the tray icons are missing), and the **About** button and box (version, translated notices and the Ko-fi link) | Qt 6 Widgets and Qt 6 Test | see below |
| `tests/cache-limit.sh` | Controller: `set-cache-limit` saving and validating the limit, refusing (exit 4) a limit below the kept files while mounted, `cache` output, and `serve` passing `--vfs-cache-min-free-space 5G` and `--vfs-cache-max-size` | Bash only (commands are mocked) | `./tests/cache-limit.sh` |
| `tests/language.sh` | Controller language rules: saved choice over locale, locale precedence, `set-language` and its validation, translated messages. Also checks the controller version and its format | Bash only | `./tests/language.sh` |
| `tests/language-rule.sh` | Shared interface language cases against the controller, tray and Dolphin actions plugin | Bash, C++20, Qt 6 Widgets, KF6 KIO and Core Addons | `./tests/language-rule.sh` |
| `tests/app-lifetime.sh` | The drive is mounted only while the app is open: the unit is bound to `positron-drive-app.scope` and has no `[Install]`, `mount` refuses without the scope, **Open at login** writes and removes the autostart entry (with Desktop Entry quoting), `status` reports it, and `migrate` turns a unit enabled by an earlier build into the entry | Bash only (commands are mocked) | `./tests/app-lifetime.sh` |
| `tests/app-processes.sh` | The real tray, offscreen: it ends when its parent `AppRun` is killed (`SIGKILL`) and when the AppImage runtime it watches ends, also when that runtime is gone before it starts | C++20, Qt 6 Widgets, `pgrep` | `./tests/app-processes.sh` |
| `tests/dolphin.sh` | Controller: the Dolphin integration state (`absent`/`on`/`off`), installing and updating it from a fake AppImage with the `environment.d` file and the one-time relogin notice, turning it off, removing the old `install-dolphin.sh` setup only when it is ours, and `pin`/`unpin` (rc call, notifications, cache limit exit 4, files outside the drive) | Bash only (commands are mocked) | `./tests/dolphin.sh` |
| `tests/badges.sh` | Dolphin badge plugin, built from its source: a pinned complete file is *kept*, an unpinned complete file *temporary*, a partly cached, uncached or re-downloading pinned file *partial*, and folders reflect the least complete known descendant only when they contain cached or pinned files, the drive badge, and the folders to reload after Drive events (parents, bad paths, an incomplete record, a restarted file) | C++20, Qt 6 Core and Concurrent, KF6 KIO | `./tests/badges.sh` |
| `tests/mount-cache.sh` | `vfs/evict-file` on a real FUSE mount of a local folder (of FUSE type `fuse.positron-rclone`): selective eviction, mount stays the same, data is read again correctly, invalid paths rejected, open files and pending uploads reported busy and upload still completes | A patched `rclone-protondrive`, FUSE 3, Python 3 | `./tests/mount-cache.sh PATH/TO/rclone-protondrive` |
| `tests/offline-cache.sh` | `vfs-offline.patch` on a mount of an SFTP remote served by rclone on localhost, stopped to cut the connection: pinned files stay listed and readable across a remount, offline edits reach the server on reconnect, the cached copy survives a missing hash, changed small and large files are downloaded again once back online, and pins survive an outage but return to normal cleanup after confirmed remote deletion; then the Proton Drive backend, with a saved session and a proxy that refuses every connection, mounts read-only from a saved listing, refuses changes, reports `offline`, keeps the session and never tries a password login | Same as above | `./tests/offline-cache.sh PATH/TO/rclone-protondrive` |
| `tests/pin-cache.sh` | `vfs/pin-file`: pinned file survives age-based cleanup and a remount, eviction refuses it, unpinning restores cleanup, remote file untouched, pins follow file and folder renames and are dropped on delete, the pin file path, a corrupt pin file does not stop the mount, and with `--vfs-cache-max-size` pinning past the limit is refused and `vfs/stats` reports `bytesPinned` | Same as above | `./tests/pin-cache.sh PATH/TO/rclone-protondrive` |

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

`scripts/update-rclone.sh vX.Y.Z --test-only` builds a patched rclone from a tag and runs the three FUSE tests. In a patched rclone tree, `go test ./vfs/...` runs rclone's own VFS tests plus `TestSameFingerprint`, `TestPinRefreshRound`, `TestRecordPinRefresh` and the `TestSavedListing…` tests for snapshot persistence, fallback, namespace changes and writeback. In `third_party/go-proton-api`, `go test -run 'TestDriveEventPaging|TestVerificationToken' .` tests the module patches; `TestBlockVerifier` in `third_party/Proton-API-Bridge` needs a module file that points at the patched `go-proton-api`, as the CI job does.

Shell scripts should also pass `bash -n`. The build script runs it on `AppRun` and the controller, and validates the desktop file with `desktop-file-validate`.

## Continuous integration

GitHub Actions runs [CI](../.github/workflows/ci.yml) on every push and pull request.

- Ubuntu 24.04 checks Bash syntax and the desktop entry and runs the eight mocked controller tests with `LANG=C`.
- An Arch Linux container provides Qt 6.5+ and KF6 development headers. It runs the settings test offscreen with and without version `0.0.0`, then runs the interface language probes of the controller, tray and Dolphin plugin and the badge test, and builds the Dolphin plugins with `scripts/build-dolphin-plugins.sh`.
- An Ubuntu 24.04 VM runs the rclone job directly for access to `/dev/fuse`. It verifies the AppImage's rclone tag and commit, selects Go from that checkout's `go.mod`, applies the patches with `scripts/apply-rclone-patches.sh`, runs `go test ./vfs/... ./backend/protondrive/` and the patched `go-proton-api`'s `TestDriveEventPaging`, builds rclone and runs the three FUSE tests.

The [latest rclone workflow](../.github/workflows/rclone-latest.yml) runs on Mondays at 05:23 UTC and can also be started manually. It runs `scripts/apply-rclone-patches.sh` on a temporary checkout of the latest GitHub release, so it also fails when that release requires other versions of the two patched modules. The first GitHub run is pending.

The [Proton announcements workflow](../.github/workflows/proton-upstream.yml) runs on Mondays at 05:41 UTC and can also be started manually. It runs `.github/workflows/check-proton-upstream.sh`, which fails when the *Current Status* section of the [Proton Drive SDK README](https://github.com/ProtonDriveApps/sdk#current-status) differs from `.github/proton/sdk-current-status.md`, or when a `cli/vX.Y.Z` tag newer than the CLI that `scripts/build-appimage.sh` downloads exists. That section is where Proton announces the date and migration steps of its cryptographic model change ([roadmap item 12](roadmap.md#12-follow-protons-cryptographic-model-change)). After reading a change, record it in the roadmap and copy the new section to the recorded file. For a run without network, set `PROTON_SDK_README` to a README file and `PROTON_CLI_TAGS` to a file of tags. The first GitHub run is pending.

## Writing tests

- A test guards behaviour a plausible change could break: the controller's state rules and exit codes, the switch/rollback logic, the busy and pin rules of the patches.
- A bug fix comes with a test that fails without the fix, when the bug can be reproduced without a Proton account.
- Mock external commands through `PATH` (as `mount-recovery.sh` does) or a fake controller (as `settings-toggle.cpp` does) rather than touching the real user session.
- Tests create everything in `mktemp -d` and clean up in an `EXIT` trap, unmounting FUSE first.

## Manual release checklist

Run in a test desktop profile or a throwaway user when possible.

1. `--appimage-extract-and-run --versions` prints the Positron Drive version first, then rclone `v1.76.0-positron-drive`, Proton CLI 0.9.0 and the wrapper help. `--appimage-updateinformation` prints `gh-releases-zsync|Frerol|positron-drive|latest|PositronDrive-*x86_64.AppImage.zsync`, and `dist/` has the `.zsync` next to the AppImage. With the previous release integrated in Gear Lever, publishing this one makes Gear Lever offer the update.
2. `sha256sum -c` passes for the AppImage.
3. Launch: the settings window opens with the colour **icon** in its decoration, and the monochrome icon appears in the system tray, sharp at the tray's size. Switch the colour scheme between Breeze and Breeze Dark (System Settings → Colours & Themes): the tray icon turns dark or light to match, without restarting the app.
4. Copy a large file into the drive: the window and tray show *Uploading 1 file…*. Turning **Mount Proton Drive** off asks first; *Keep mounted* leaves it on. Repeat in the KDialog/Zenity menu (see the fallback step below).
5. With the drive mounted, disconnect the network and run `systemctl --user restart positron-drive.service`: the tray gets an amber dot and a notification, and the window explains it. Reconnect: the drive mounts and the tray says so.
6. Switch **Language** to Português (Brasil) and back: the window and the tray menu change at once. **About** in the window and in the tray menu shows the app version, the notices and the Ko-fi link, which opens in the browser.
7. Close the window: the tray stays. Left-click reopens it. The menu status matches the real mount state. Launch the AppImage again: the window comes back and no second tray appears. With the drive unmounted, **Quit** ends the app at once. With it mounted, **Quit** asks; **Cancel** keeps everything, **Quit and unmount** unmounts and ends the app. Mount again, open the system monitor and kill one of the app's processes with SIGKILL, in turn: the one named after the AppImage file (the runtime), `AppRun`, and `positron-drive-tray`. Each time, the tray icon disappears and `~/ProtonDrive` is unmounted within seconds (`findmnt ~/ProtonDrive` prints nothing) and `systemctl --user is-active positron-drive.service` says `inactive`.
8. Sign in with an account you control. The success message appears.
9. Mount, open the folder from the window and from the tray. Upload a temporary file and confirm it on the web.
10. **Free cached space** for a closed, uploaded file: *Cached content removed.*; for an open file: the busy message.
11. Toggle **Open at login** on and off and check that `~/.config/autostart/positron-drive.desktop` appears and disappears. With it on, log out and back in: the app opens in the tray without the window and the drive mounts.
12. Kill rclone (`systemctl --user kill positron-drive.service`) and confirm the service restarts and the mount recovers.
13. Set **Cache limit** to 5 GB while mounted: the message says it applies at the next mount; unmount and mount, then read large files until the cache passes 5 GB and check that the use line drops back under it within a few minutes. Keep files totalling more than the limit: the last one is refused with the limit message. Set it back to **No limit**.
14. With Dolphin installed, the window shows **Dolphin integration** on, with the relogin hint. Log out and back in, then open Dolphin from a terminal (`dolphin ~/ProtonDrive`): reading a file whole turns its badge from the outline check to the amber clock, and turning **Keep in cache** on turns it into the green check; turning **Keep in cache** on shows notifications and the switch checked the next time the menu opens, and **Free cached space** then gives the turn-off message; turning it off and freeing succeeds. Turn the integration off, log out and back in: no badges or switch, and `~/.local/share/positron-drive/dolphin` is gone. A setup made by the old `install-dolphin.sh` (launcher in `~/.local/bin`) is removed at the first start.
15. Without Qt (for example `--appimage-extract` and run `AppRun` with `QT_QPA_PLATFORM=invalid`), the KDialog or Zenity menu appears and works. Its **About** box shows the same app version.
16. Upgrade from v0.3.0: with the old version signed in, mounted, its "mount at login" switch on, a kept file and Português (Brasil) chosen, quit it and launch the new AppImage. The drive mounts again at `~/ProtonDrive` without signing in, **Open at login** is on (autostart entry), the language is kept, the kept file is still kept, and the old data directory and unit file (named at the top of the `migrate` branch in `app/positron-drive-control`) are gone.
17. Integrate the AppImage with Gear Lever and check that it shows the release version and that the app name has no appended hash.
18. Clean up the test files on the drive.

Write down in the release notes which steps ran, on which distribution and desktop, and which did not.

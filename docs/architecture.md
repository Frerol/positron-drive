# Architecture

## 1. Overview

```text
                     ┌──────────────── AppImage (read-only, mounted while it runs) ───────────────┐
 user launches  ───▶ │ AppRun ──installs──▶ ~/.local/share/positron-drive/bin/* + user unit      │
                     │   │                                                                          │
                     │   ├─▶ positron-drive-tray (Qt 6)  ── settings window + tray icon          │
                     │   └─▶ KDialog/Zenity menu (fallback when the tray binary fails)              │
                     └───────────────┬──────────────────────────────────────────────────────────────┘
                                     │ every action
                                     ▼
   positron-drive-control {status|login|mount|unmount|auto-on|auto-off|release|pin|unpin|…}
                 │            │                         │                               │
          proton-drive   protondrive wrapper     systemctl --user           rclone-protondrive rc
          auth login     configure → rclone.conf  start/stop                 (Unix socket)
                                                       │                               │
                                                       ▼                               │
                              positron-drive.service ─ ExecStart: control serve     │
                                                       │                               │
                                                       ▼                               ▼
                           rclone-protondrive mount positron-drive: ~/ProtonDrive  ◀┘
                             --vfs-cache-mode full --rc (unix://$XDG_RUNTIME_DIR/positron-drive/rc.sock)
                                                       │
                                     Dolphin plugins ──┘ (read cache and runtime files; pin through the controller)
```

Design principles:

- **One controller.** Every interface (Qt window, tray, KDialog/Zenity menu, tests) calls the Bash controller. No UI talks to rclone or systemd directly; the Dolphin plugin's **Keep in cache** action runs `control pin`/`unpin` too.
- **The drive is mounted exactly while the app is open.** `AppRun` runs the app in a transient systemd scope, `positron-drive-app.scope`, and the mount unit is bound to it (`BindsTo=`, `After=`). However the app ends (**Quit**, closing the window without a tray, logging out, or the process being killed, even with `SIGKILL`), systemd stops the unit, and rclone unmounts cleanly on `SIGTERM`. The unit cannot start without the scope. systemd still owns the rclone process, and the executables it needs are copied out of the AppImage, so replacing the AppImage file does not break a running mount.
- **State is read, not remembered.** The UI never stores whether the drive is mounted. It asks `control status` every 3 seconds, so external changes are reflected.
- **Never take over a foreign mount.** The app only touches a mount whose source is `positron-drive:`.
- **Small, inspectable patches.** The rclone changes are six focused patches, plus four to the two Go libraries its Proton Drive backend uses, applied to pinned upstream releases. See [rclone patches](rclone-patches.md).

## 2. Components

| Component | Source | Installed as | Role |
| --- | --- | --- | --- |
| `AppRun` | `app/AppRun` | AppImage entry point | Installs components, reloads systemd, runs the tray, falls back to a KDialog/Zenity menu |
| Controller | `app/positron-drive-control` | `~/.local/share/positron-drive/bin/positron-drive-control` | All actions and the language setting; also the service's `ExecStart` |
| Tray and settings | `app/tray.cpp` | `usr/bin/positron-drive-tray` inside the AppImage | Qt 6 settings window and `QSystemTrayIcon` |
| User unit | `app/positron-drive.service` | `$XDG_CONFIG_HOME/systemd/user/positron-drive.service` | Runs and restarts the mount |
| Patched rclone | rclone v1.76.1 + `patches/*.patch` | `bin/rclone-protondrive` | FUSE mount (type `fuse.positron-rclone`), VFS cache, uploads with Proton's block verifier, `vfs/evict-file`, `vfs/pin-file`, offline use and pin refresh, starting without a connection, Drive change events |
| Official Proton Drive CLI | Proton, 0.9.0 binary | `bin/proton-drive` | Browser sign-in, session stored in the Secret Service keyring |
| Community wrapper | `danslabs/protondrive-for-linux`, pinned commit | `bin/protondrive` | Turns the Proton CLI session into an rclone remote |
| Icon | `app/positron-drive.svg`; tray: `app/positron-drive-tray-light.svg` and `-dark.svg` | `usr/share/icons/hicolor/*/apps/` and `positron-drive.png` in the AppImage | Colour icon for the app, window and notifications; the tray shows the monochrome icon that matches the colour scheme (`darkScheme()`: Qt's colour scheme, else the palette), switches when the scheme changes, and paints its circle with the drive's state (`stateIcon`) |
| Desktop entry | `app/positron-drive.desktop` | AppImage root | Metadata for AppImage integrators |
| Dolphin integration | `app/dolphin/`, built by `scripts/build-dolphin-plugins.sh` | `usr/lib/positron-drive/dolphin/` in the AppImage; installed by the controller to `~/.local/share/positron-drive/dolphin/`, loaded through `~/.config/environment.d/positron-drive.conf` | Cache badges, the drive badge, the **Keep in cache** action, the *Positron Drive* Places entry and reloads after Drive events. See [Dolphin integration](dolphin-integration.md) |

## 3. Files and paths

| Path | Contents | Created by |
| --- | --- | --- |
| `~/ProtonDrive` | Mount point | `control serve` |
| `~/.local/share/positron-drive/bin/` | Controller, `rclone-protondrive`, `proton-drive`, `protondrive` | `AppRun` (only changed files are replaced, atomically) |
| `~/.local/share/positron-drive/rclone.conf` | rclone config with the `positron-drive` remote. **Contains session credentials** | Wrapper during `login` |
| `~/.local/share/positron-drive/cache/vfs/positron-drive/…` | Cached file data, mirroring the drive's paths | rclone |
| `~/.local/share/positron-drive/cache/vfsMeta/positron-drive/…` | Per-file JSON metadata (size, cached ranges `Rs`, dirty flag) | rclone |
| `~/.local/share/positron-drive/cache/vfsDirs/positron-drive/…` | Last successful folder listings and subsequent mount changes, stored as private JSON snapshots | Offline patch |
| `~/.local/share/positron-drive/cache/vfsPins/positron-drive.json` | JSON object of pinned paths (relative to the mount) | Pin patch |
| `$XDG_CONFIG_HOME/systemd/user/positron-drive.service` | User unit | `AppRun` |
| `$XDG_RUNTIME_DIR/positron-drive/` (mode 0700) | `rc.sock`, the rclone remote-control socket; `backend-state`, the Proton Drive backend state; `changed-dirs`, the folders Drive events changed, for the Dolphin plugin | systemd `RuntimeDirectory=` |
| `$XDG_RUNTIME_DIR/positron-drive-app/show` | A request from a second launch to show the running app's window; the tray watches the folder and deletes the file | `AppRun` |
| `$XDG_CONFIG_HOME/autostart/positron-drive.desktop` | **Open at login**: an XDG autostart entry, `Exec="$APPIMAGE" --autostart` | Settings window or `control auto-on` |
| `$XDG_CONFIG_HOME/positron-drive/cache-limit` | Cache size limit in GiB (a whole number). Absent means "no limit" | Settings window or `control set-cache-limit` |
| `~/.local/share/positron-drive/dolphin/` | Dolphin plugins, badge images and the Places icon, when the integration is on | `control dolphin-sync` |
| `$XDG_CONFIG_HOME/environment.d/positron-drive.conf` | Adds the Dolphin plugins to `QT_PLUGIN_PATH` for the session, when the integration is on | `control dolphin-sync` |
| `~/.local/share/user-places.xbel` (our entry only) and `~/.local/share/icons/hicolor/scalable/places/positron-drive-place.svg` | The *Positron Drive* Places entry and its icon; the entry is hidden while the drive is not mounted | `control dolphin-sync`, `control dolphin-place` |
| `$XDG_CONFIG_HOME/positron-drive/dolphin` | Dolphin integration choice: `on` or `off`. Absent means on | Settings window or `control set-dolphin` |
| `$XDG_CONFIG_HOME/positron-drive/language` | Interface language choice: `en` or `pt_BR`. Absent means "system default" | Settings window or `control set-language` |

`AppRun` and the controller run with `umask 077`, so everything they create is private to the user. The controller exports `RCLONE_CONFIG` and `RCLONE_CACHE_DIR`, so the app never reads or writes your personal `~/.config/rclone/rclone.conf` or default cache. `serve` writes `app_version = external-drive-positron_drive@<version>-<channel>` (the `version` and `channel` set at the top of the controller; `beta` for release candidates, `stable` for a final release) into the remote's section of `rclone.conf` before mounting, so every Proton Drive API request names Positron Drive as the client, as Proton asks third-party clients to do; `login` passes the same value to the wrapper's `configure` in the environment. `serve` also writes `replace_existing_draft = true`, so a draft left by a failed upload is replaced instead of blocking every later upload of that file; only drafts are replaced, never uploaded files. The mount must not get it from the environment or a flag: rclone treats a backend option set outside the config file as a different remote and names the mount `positron-drive{hash}:`, with its own cache folders, which the controller and the Dolphin plugin do not recognise.

## 4. Controller reference

`positron-drive-control COMMAND [ARGS]`. Messages for people go to stderr, results to stdout.

| Command | Does | Output and exit status |
| --- | --- | --- |
| `version` | Reports the Positron Drive release | Prints the version as `MAJOR.MINOR.PATCH`. Always 0 |
| `status` | Reads the mount, backend and unit state. "Mounted" means `findmnt` reports source `positron-drive:` at `~/ProtonDrive` **and** `stat` answers within 2 s | Prints `mounted\|unmounted enabled\|disabled UPLOADS PROBLEM`. `enabled` means the app opens at login (the autostart entry exists). `UPLOADS` is the number of files uploading or waiting to be uploaded (from rclone's `vfs/stats`: `uploadsInProgress + uploadsQueued`; 0 when unmounted or unknown). `PROBLEM` is `none`, `offline`, `disconnected`, `signin` or `failed` (see [Service problems](#service-problems)). Always 0 |
| `login` | Refuses if the unit is active (mounted) or `secret-tool` is missing. If the unit keeps failing (`activating` or `failed`), stops it and resets its failed state first. Runs `proton-drive auth login`, then `protondrive --backend rclone configure --from-proton-cli-session`, then starts the unit again if it had been stopped for this | 0 on success, non-zero otherwise |
| `serve` | Used by the unit. Removes the previous backend state and changed-folders file, and writes `app_version` and `replace_existing_draft` to the remote. Requires `fusermount3` and a saved session in `rclone.conf`. Detaches a stale mount of this app (source `positron-drive:` and `stat` says *Transport endpoint is not connected*), refuses any other existing mount, creates `~/ProtonDrive`, then sets `POSITRON_DRIVE_BACKEND_STATE`, `POSITRON_DRIVE_OFFLINE_START=1` and `POSITRON_DRIVE_CHANGED_DIRS` (see [Service problems](#service-problems)), shows the Places entry when the Dolphin integration is on, and `exec`s `rclone-protondrive mount positron-drive: ~/ProtonDrive --vfs-cache-mode full --vfs-cache-min-free-space 5G [--vfs-cache-max-size NG] --dir-cache-time 40m --rc --rc-no-auth --rc-addr unix://…/rc.sock`, with `--vfs-cache-max-size` only when a cache limit is saved | Runs until stopped. 1 if the folder is used by another mount; **6** without a saved session (the unit does not retry it) |
| `mount` | Requires the remote and the running app (`positron-drive-app.scope` active). `systemctl --user start` the unit, then polls once a second, up to 20 times, until the mount, the socket and `stat` are all ready | 0 when ready; **7** if the app scope is inactive; 1 for other failures |
| `unmount [--force]` | Without `--force`, refuses while files wait to be uploaded. Otherwise `systemctl --user stop` the unit (rclone gets up to 75 s to finish) | **5** with the pending count on stdout and a message on stderr when refused; otherwise systemctl's status |
| `auto-on` | Requires the remote and `$APPIMAGE` (set by the AppImage runtime). Writes the autostart entry atomically, quoting the path as the Desktop Entry rules ask | 0, or 1 with a message when the remote or `$APPIMAGE` is missing |
| `auto-off` | Deletes the autostart entry | 0 |
| `release [--notify] FILE...` | Each path must be a regular file under `~/ProtonDrive/`. Validates the whole selection, then calls `vfs/evict-file` with `unpin=true` for each file in order: a kept file stops being kept and its cached copy is removed. A file that is open or has an upload pending is counted and keeps both the pin and the copy; the loop goes on, and the first rclone failure stops it. With `--notify`, the result is also a desktop notification | 0 with the result (*Cached content removed.*, *The file already has no cached content.* or *N files freed from the cache.*); **3** when a file is busy (the summary names how many were freed and how many were busy); 1 for other errors; 2 usage |
| `pin\|unpin [--notify] FILE...` | Each path must be a regular file under `~/ProtonDrive/`. Validates the selection, then processes files in order. `pin` downloads and pins each file (`vfs/pin-file`, one-hour timeout per file); `unpin` returns each to normal cleanup. On the first failure, completed changes stay in place. With `--notify`, several files get one summary notification and a single file keeps its existing notifications | 0 with the result message; **4** on the first cache limit refusal; 1 for other errors; 2 usage |
| `dolphin` | The Dolphin integration state | `absent` (no `dolphin` command), `on` (the default) or `off`. Always 0 |
| `set-dolphin on\|off` | Saves the choice atomically, then runs `dolphin-sync` | As `dolphin-sync`; **2** for another value |
| `autostart-sync` | When the app opens at login and `$APPIMAGE` is set, rewrites the autostart entry if it points at another file (an updater such as Gear Lever may move or rename the AppImage). `AppRun` runs it at every start | Always 0 |
| `dolphin-sync` | With Dolphin present: removes the old `install-dolphin.sh` setup when it is ours; when on, copies the plugins and badges from `$APPDIR/usr/lib/positron-drive/dolphin` (`.new` + `mv -fT`) and writes `~/.config/environment.d/positron-drive.conf`, printing *Log out and back in once…* the first time; when off, removes both. `AppRun` runs it at every start | 0; 1 with a message when on and `$APPDIR` has no plugins |
| `dolphin-place show\|hide` | With the integration on, shows or hides our Places entry with KDE's `IsHidden` flag. `serve` shows it; the unit's `ExecStopPost` hides it when the drive stops, so Dolphin does not offer an empty folder. It shows only an entry it hid itself, never one the user hid | **0**; **2** for another value |
| `cache` | Reads the cache limit and, while mounted, the cache use from `vfs/stats` | Prints `LIMIT USED PINNED`: `LIMIT` is `off` or the limit in GiB; `USED` and `PINNED` are the bytes in the cache and those of kept files, or `-` while unmounted or when rclone does not answer. Always 0 |
| `set-cache-limit off\|GIB` | Saves the limit atomically (`off` deletes the file). While mounted, refuses a limit smaller than the kept files, which cleanup could never meet. The limit applies at the next mount | 0 (while mounted, with *The new limit applies the next time the drive is mounted.*); **4** when kept files exceed it; **2** for an invalid value |
| `language` | Prints the effective interface language | `en` or `pt_BR`. Always 0 |
| `set-language system\|en\|pt_BR` | Saves the choice atomically; `system` deletes the file | 0, or **2** for another value |
| `migrate` | First, if `graphical-session.target.wants/positron-drive.service` exists (the unit was enabled by an earlier build that still mounted at login without the app), disables the unit and writes the autostart entry instead. Then moves an installation made by v0.3.0 and earlier, which used other names for the data and config directories, the unit, the rclone remote, its cache folders and the pin file (the old names are in the controller). When the old data directory exists: records whether the old unit was enabled and running (in `migration` inside the data directory, kept across interruptions), stops, disables and resets it, detaches a stale old mount, refuses a live one, and moves the directory to `~/.local/share/positron-drive`. While that record exists: renames the old remote section of `rclone.conf` and the old entries one level under the cache (`vfs/`, `vfsMeta/`, `vfsPins/`…), moves the language file, removes the old controller and unit file and, once `positron-drive.service` is installed, writes the autostart entry if the old unit was enabled, starts the unit if it was running and deletes the record. Each step checks what is left, so a rerun finishes an interrupted migration | 0 when done or nothing to do; 1 with a message when both data directories exist or the old drive is still mounted |
| anything else | Prints usage | **2** |

The Qt window and the fallback menu map these exit codes (including **4** from `set-cache-limit`) to the messages in the [user guide](user-guide.md#8-managing-the-cache). Keep them in sync when you add a code. On exit **7** from `mount`, both UIs show *Open Positron Drive to mount the drive. It stays mounted while the app is open.* On exit 5 from `unmount`, both UIs ask *Unmount anyway* / *Keep mounted* and rerun `unmount --force` on the first answer. `pin`, `unpin` and `release` also run from the Dolphin context menu, detached with `--notify`, which turns the result into a desktop notification. Messages the controller prints itself are in the interface language, so the UIs show them as they are.

## 5. Runtime flows

### Launch

1. `AppRun` sets `umask 077` and handles `--versions` and `--install-components`. Unless it already runs in the app's scope, it checks `positron-drive-app.scope`: if it is active, another instance runs, so it writes the `show` request and exits 0; otherwise it re-executes itself with `systemd-run --user --scope --collect --unit=positron-drive-app.scope` (marking the environment with `POSITRON_DRIVE_SCOPE`). Everything below runs in that scope. It then runs the AppImage's own controller with `migrate` (see [the controller reference](#4-controller-reference)). If that fails, it shows the message in a KDialog or Zenity error box and exits.
2. `install_components` copies the four executables to `bin/` (via a temporary `.name.new` and `mv -T`, so a running copy is never half-written) and installs the unit if it differs.
3. `systemctl --user daemon-reload`. Failure here ends the app with *A systemd user session is required…*. Then `control migrate` again, which restores the old unit's state on the new unit after an upgrade and does nothing otherwise.
4. Runs `usr/bin/positron-drive-tray "$APPDIR"`, adding `--autostart` when the app was opened at login. When the tray ends, `AppRun` ends with its status, and the scope with it.
5. Only when the tray could not start (exit 127: no Qt 6 on the host; 134: Qt aborted, for example without a display) does `AppRun` show a KDialog or Zenity menu in a loop with the same actions. With `--autostart` it mounts first. Closing the menu quits: when mounted it asks *Quit and unmount* / *Cancel* (and about pending uploads), unmounts and exits; if unmounting fails, the menu stays.

### Tray process (`app/tray.cpp`)

1. Builds the icon from every PNG size in `$APPDIR/usr/share/icons/hicolor/*/apps/` (falls back to `$APPDIR/positron-drive.png`) and sets it as the application and window icon. It does not set a desktop file name: launchers such as Gear Lever install the entry under their own name, and a stale match would show the wrong icon.
2. Creates the settings window. It starts `control status` now and every 3 s.
3. Ends with the rest of the app, so that killing any of its processes unmounts the drive: `AppRun` exports its PID (`POSITRON_DRIVE_APPRUN_PID`), and the tray asks the kernel for `SIGKILL` when its parent dies (`PR_SET_PDEATHSIG`; not `SIGTERM`, which an ignored disposition inherited from whatever started the app would swallow); `AppRun` also exports the PID of the AppImage runtime (`POSITRON_DRIVE_RUNTIME_PID`; `find_runtime` first checks whether `AppRun`'s parent runs the AppImage, as with `--appimage-extract-and-run`. Otherwise it looks for a detached process running the same AppImage that shares a non-stdio pipe with `AppRun` and leaves the PID empty if none matches). The runtime stays outside the scope and is what a system monitor shows as the app. The tray watches it with a pidfd (or every 2 s without one) and exits when it ends, without asking. When the tray is killed, `AppRun` ends with it. In the fallback menu, a background loop checks every 2 s and stops the scope when the runtime disappears or its recorded start time no longer matches. It checks only the PID if no start time was recorded and ends by itself when `AppRun` does. The app exits with `QApplication::exit()`, not `quit()`, which in Qt 6 first asks each window to close.
4. Watches `$XDG_RUNTIME_DIR/positron-drive-app/` (`QFileSystemWatcher`) and shows the window when a `show` request appears, then deletes it.
5. If no system tray is available, the window is the app: closing it or pressing Escape quits as below.
6. Otherwise shows the tray icon and its menu, and the window unless started with `--autostart`, in which case it mounts the drive (a failure is notified, as the window is hidden). Closing the window does not quit (`quitOnLastWindowClosed` is false).
7. **Quit** (tray menu, or closing the window without a tray) waits for any running action and reads the resulting mount state before proceeding. If the drive is unmounted, the app exits immediately. If the drive is mounted, the app asks *Quitting Positron Drive unmounts the drive.* with **Quit and unmount** / **Cancel**, then runs `unmount`; on exit 5 it asks about pending uploads, and *Keep mounted* cancels the quit. After confirmation, the app quits once `unmount` succeeds; if it fails, the window shows *The drive could not be unmounted, so Positron Drive stays open.* Being killed or logging out cannot ask: the drive is unmounted anyway, and pending uploads resume at the next mount.

While an action runs, the window kills any running status probe, ignores probe results, disables every control and shows feedback. When the action finishes, it maps the exit code to a message and refreshes. A switch therefore always ends in the real state, even after a failure.

### Sign-in

`login` → official `proton-drive auth login` opens the browser and stores the session in the keyring → the wrapper reads that session and writes the `positron-drive` remote into the app's `rclone.conf`.

### Mount and unmount

`mount` → `systemctl --user start` → unit runs `control serve` → stale-mount recovery → `rclone mount`. The unit has `Restart=on-failure` with a 10 s delay. Whenever it stops, its `ExecStopPost` runs `control dolphin-place hide`. `unmount` stops the unit; systemd sends SIGTERM and rclone flushes what it can within `TimeoutStopSec=75s`. rclone then exits with 143, which the unit lists in `SuccessExitStatus`, so a stopped drive is `inactive`, not `failed`, and shows no error.

### Service problems

The Proton Drive backend writes one word to `$XDG_RUNTIME_DIR/positron-drive/backend-state` when it finishes starting, detects a rejected session, or loses or regains the connection. `serve` clears the old file at the beginning of each attempt and passes the path to rclone in `POSITRON_DRIVE_BACKEND_STATE`. The unit preserves its private runtime directory during restarts so the state can be read between attempts.

| Backend state | Meaning |
| --- | --- |
| `ok` | The backend started successfully |
| `offline` | A network error or timeout prevented startup. With a saved session the drive is then mounted read-only and the backend keeps trying in the background; it writes `ok` once connected, or `signin` if Proton rejects the session |
| `disconnected` | The backend had connected, but the system lost its route to the internet or repeated requests for Drive events failed to reach Proton Drive. File data can still be written to the cache and uploaded later. Renaming, moving, deleting and creating folders require a connection. The backend writes `ok` when Proton responds or `signin` if Proton rejects the session (see [rclone patches § Change notifications](rclone-patches.md#change-notifications-protondrive-change-notifypatch-and-the-module-patches)) |
| `signin` | Proton rejected the session |
| `failed` | Another error prevented startup, for example a rate limit or a malformed request |

`serve` also sets `POSITRON_DRIVE_CHANGED_DIRS` to `$XDG_RUNTIME_DIR/positron-drive/changed-dirs` (cleared at each start), where the mount appends the folders Drive events report changed for the Dolphin plugin to reload, and `POSITRON_DRIVE_OFFLINE_START=1`, which lets the backend mount without reaching Proton Drive (see [rclone patches § Keeping the session](rclone-patches.md#keeping-the-session-protondrive-keep-sessionpatch)).

While mounted, `status` reports `offline`, `disconnected` or `signin` when the file says so: `offline` then means the drive is mounted read-only and has not reached Proton Drive yet. The drive stays mounted until the user unmounts it, then sign-in is available again. Other problem reports apply to an unmounted drive whose unit is `failed` or in systemd's `auto-restart` loop. A stopped unit reports `none`. For a failing unit, a missing saved session takes precedence and reports `signin`; `serve` exits **6** and systemd stops retrying. If the backend reported `ok` but the unit failed, `status` reports `failed`. Otherwise, when the state file is absent, `status` falls back to matching the unit's last 30 journal lines for compatibility with older rclone builds. The fallback looks for *couldn't initialize a new proton drive instance* followed by a network or authentication error, and reports `failed` for other errors.

The unit retries with `Restart=on-failure`, waiting 10 s after the first failure and longer after each one, up to 15 min (`RestartSteps`, `RestartMaxDelaySec`).

The tray shows the problem in its menu and tooltip and paints the circle of its icon in colour with a mark cut out (`stateIcon` in `app/tray.cpp`, Breeze's colours): green plus while mounted, red minus while unmounted, amber plus for `offline` and `disconnected`, red exclamation mark for `signin` and `failed`. Until the first probe it is the monochrome icon. The settings window shows the explanation under the switches. The tray notifies when a problem appears, when the drive mounts again after one, when a read-only drive reaches Proton Drive, when a lost connection returns, and when the drive stops being mounted without the user turning it off in the window.

### Open at login

`auto-on` writes `~/.config/autostart/positron-drive.desktop`, which starts the AppImage with `--autostart` at login: the app opens in the tray without showing the window and mounts the drive. The unit has no `[Install]` section and cannot be enabled. `migrate` turns a unit enabled by an earlier build into the autostart entry, so users who mounted at login keep doing so. The entry holds the AppImage's path; every start of the app (`autostart-sync`) points it at the AppImage that is running, so moving the file or an update by Gear Lever is followed once the app is opened from its new place.

### Free cached space

Dolphin context menu (*Free cached space*, enabled when the cache holds content for a selected file) → `positron-drive-control release --notify FILE...`, detached → `rclone rc --unix-socket rc.sock vfs/evict-file fs=positron-drive: file=<relative path> unpin=true` per file → JSON `{"removed": bool, "busy": bool, "unpinned": bool}` or an error; desktop notifications. A busy file keeps its pin and its copy. See [rclone patches](rclone-patches.md#vfsevict-file).

### Pin and unpin

Dolphin switch (state read from `vfsPins/positron-drive.json`) → `positron-drive-control pin|unpin --notify PATH`, detached → `rclone rc … vfs/pin-file pinned=true|false` with a one-hour timeout → desktop notifications. See [Dolphin integration](dolphin-integration.md).

### Cache limits

rclone removes unused files that are not kept, oldest first, while the disk has less than 5 GiB free (always on) or the cache is larger than the limit chosen in the window (**Cache limit**, *no limit* by default). Kept files are never removed, so pinning refuses a file that would make the kept files alone larger than the limit (checked with its size before downloading it, and again after), and `set-cache-limit` refuses a limit below them. A cache over its limit because of open or not yet uploaded files is not an error: cleanup removes what it can and tries again every minute. The window shows the cache use from `control cache` while mounted.

### Proton Drive API use

Proton asks personal projects not to poll its API or traverse the file tree often. What the app asks Proton for, and when:

- **Sign-in**: `login` runs the official CLI's sign-in, then the wrapper's `configure`. Each mount start signs in once with the saved session.
- **Folder listings**: when a program opens a folder whose listing is older than `--dir-cache-time` (40 min; rclone's default is 5 min) or that a Drive event marked as changed. Pinning and the pin refresher also fill missing snapshots along the kept file's path. Nothing walks the tree in the background.
- **Drive events**: once at mount start, the latest event ID of the drive; then polls for subsequent events every minute by default, with a recheck after a network failure and an extra poll when a lost route returns. The named folders are marked stale for their next use, which can be an early refresh of kept files (see [rclone patches § Change notifications](rclone-patches.md#change-notifications-protondrive-change-notifypatch-and-the-module-patches)).
- **File contents**: downloaded when read and not cached; uploaded after a write, with one request for the draft revision's verification data per upload (see [rclone patches § Block verifier](rclone-patches.md#block-verifier-the-block-verifier-module-patches)). During a lost connection, pending GET requests and new downloads are subject to a grace period. The HTTP/2 transport separately detects dead connections (see [rclone patches § Change notifications](rclone-patches.md#change-notifications-protondrive-change-notifypatch-and-the-module-patches)).
- **Free space**: when a program asks for it (for example Dolphin's status bar), at most once per `--dir-cache-time`.
- **Kept files**: Drive notifications schedule an early refresh of present kept files after a two-second batching window. A directory notification covers its subtree, a file notification covers its parent folder, and a root notification covers all pins. Only the 30-minute periodic round (`--vfs-pin-refresh-interval`) checks apparently absent paths against direct backend listings, reusing each listing within the round. Three confirmed missing periodic rounds drop the pin, with a successful ancestor listing required when the parent is missing. Events leave the confirmation count unchanged.
- **Offline**: after a failed listing, the same folder is retried no sooner than 30 s later, and only when it is used again.

The window and tray read the state every 3 s from systemd and from rclone's local `rc` socket (`vfs/stats`); that never reaches Proton.

## 6. Interface language

Every user-visible string exists in English and Brazilian Portuguese. There is no translation framework: each component keeps both texts next to each other, with English as the key or first argument.

| Component | How it translates |
| --- | --- |
| `app/tray.cpp` | `ui("English text")` looks the text up in a Portuguese table; a missing entry falls back to English. `Settings::retranslate()` and the tray's `retranslate` lambda re-apply all texts when the choice changes |
| Controller | `say 'English' 'Português'` |
| `AppRun` fallback menu | `t 'English' 'Português'`, with the language read from `control language` |
| Dolphin actions plugin | `portuguese()` chooses between two literals |
| Desktop entry | `Comment[pt_BR]` |

**Resolution rule** (implemented identically in `language::effective()` in `tray.cpp`, `ui_language` in the controller and `portuguese()` in `offline-actions.cpp`; `tests/language-rule.sh` runs all three against one table):

1. If `${XDG_CONFIG_HOME:-~/.config}/positron-drive/language` has `en` or `pt_BR` on its first line after trimming spaces and tabs from both ends, use it. A relative `XDG_CONFIG_HOME` is ignored.
2. Otherwise take the first non-empty of `LANGUAGE` (its first entry), `LC_ALL`, `LC_MESSAGES`, `LANG`. If it starts with `pt`, use `pt_BR`.
3. Otherwise use `en`.

Each component reads the file whenever it needs the language, so a change applies everywhere without restarting anything. The settings window writes the file with `QSaveFile`; the controller writes a `.new` file and renames it.

## 7. Security model

- **Credentials.** The Proton CLI keeps its session in the Secret Service keyring. The wrapper writes rclone credentials into `rclone.conf`, created with mode 0600 by the 077 umask. Anyone who can read your home directory as you can use them.
- **Remote control.** rclone's rc API runs with `--rc-no-auth`, which would be unsafe on TCP. It listens only on a Unix socket inside `$XDG_RUNTIME_DIR/positron-drive/`, which systemd creates with mode 0700. Only your user can connect. Never change it to a TCP address.
- **Cache contents.** The VFS cache stores plain copies of file content. Use disk encryption if that matters for you.
- **Path checks.** `release`, `pin` and `unpin` accept only regular files under `~/ProtonDrive/`. The rclone patches reject paths that are not valid relative paths (`..`, absolute paths, `.`), so the socket cannot touch files outside the cache.
- **Foreign mounts.** `serve` never unmounts a mount it did not create, and only detaches its own mount when it is already disconnected.
- **Supply chain.** Every input of the build is pinned by tag and commit or by checksum. See [Building and releasing](build.md).

## 8. Known limits

- Linux x86-64 only. No Flatpak or Snap packaging.
- One account and one mount point (`~/ProtonDrive`), both fixed.
- Offline, the mount can serve in-memory or saved folder listings and fully cached files. A mount started without a connection is read-only until the backend reaches Proton Drive. See [rclone patches § Offline behaviour](rclone-patches.md#offline-behaviour-vfs-offlinepatch).
- The Dolphin plugins are built against the build host's Qt 6 and KF6, so they need a host Qt and KF6 at least as new. Turning the integration on needs one log out and back in, and a running Dolphin keeps the plugins it loaded until it restarts.
- The tray reads the state by polling every 3 s, so changes from elsewhere appear with a short delay.
- Only English and Brazilian Portuguese. Adding a language means adding a text to every pair listed in §6, so a translation framework would be worth it first.

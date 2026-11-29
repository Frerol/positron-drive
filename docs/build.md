# Building and testing

## Build dependencies and inputs

Build on Linux x86-64 with Git, Bash, curl, Go 1.26 or later, a C++20 compiler, Qt 6 Widgets development files, pkg-config, desktop-file-utils, and standard Linux utilities. Network access is required for the source archives, AppImage tooling and Go modules. Set `GO=/path/to/go` to use a Go toolchain outside PATH.

| Input | Pin |
| --- | --- |
| [rclone](https://github.com/rclone/rclone/tree/v1.76.0) | v1.76.0, commit `e982ff36668f5130d94b4f70409babb3d964df42` |
| [Community wrapper](https://github.com/danslabs/protondrive-for-linux/tree/9f74ae53f47bd7a99304c2353f9d756e9cb91e78) | Commit `9f74ae53f47bd7a99304c2353f9d756e9cb91e78` |
| [Official Proton Drive CLI](https://proton.me/download/drive/cli/index.html) | 0.9.0 Linux x86-64, checked against the upstream SHA-512 |
| [appimagetool](https://github.com/AppImage/appimagetool/releases/tag/continuous) and [type2 runtime](https://github.com/AppImage/type2-runtime/releases/tag/continuous) | The SHA-256 values in the build script |

The upstream continuous download URLs can change. If a digest differs, review the new upstream version before updating the expected hash. The current build is source-and-input pinned. Compiler, Qt, filesystem compression and metadata can still vary across build hosts, so matching checksums across independent builds are outside the scope of this script.

## Produce an AppImage

```bash
./scripts/build-appimage.sh
cd dist
sha256sum -c ProtonDriveSuite-linux-x86_64.AppImage.sha256
./ProtonDriveSuite-linux-x86_64.AppImage --appimage-extract-and-run --versions
```

The builder stages the AppDir in a temporary directory and outputs the AppImage and checksum in `dist/`. Pass a directory as the first argument to override the output location. It refuses to replace an existing artifact. It does not install the app or connect to a Proton account.

## Verify a release

- Run `./tests/mount-recovery.sh` to verify that stale mounts are detached before recreating the mount folder and that active or foreign mounts are preserved.
- Compile and run the offscreen settings test with Qt 6 Test. It uses a simulated controller to verify both switches, their independence, and the failure rollback.
- Inspect the component versions with `--versions` and verify the checksum.
- Extract the AppImage in a temporary directory and run `./tests/mount-cache.sh /path/to/squashfs-root/usr/bin/rclone-protondrive`. This test uses a local FUSE mount and needs no Proton account.
- In an isolated desktop test profile, open the setup window, close it, reopen it from the tray, and toggle **Mount at login** on and off. Verify the user unit's enabled state after each change.
- Test browser sign-in and account setup with an account you control. Mount, upload a temporary file, and confirm it arrives remotely before testing eviction. Validate automatic mounting by signing out and back in after the test.

The FUSE test verifies selective removal, continued mount identity, subsequent reads, rejection of invalid paths, and protection for open and pending-upload files. The standalone updater in `scripts/update-rclone.sh` is retained for users of the separate patched rclone binary. Updating the AppImage requires rebuilding it because it bundles its own executables.

## Dolphin integration

On KDE Plasma 6, run `./scripts/install-dolphin.sh` with the Qt 6 and KDE Frameworks 6 KIO and KCoreAddons development files installed. Set `KF6_INCLUDE_DIR` if your distribution puts the headers somewhere other than `/usr/include/KF6`. The action helper also needs Python 3 and `notify-send`. Reopen Dolphin from the application menu.

The integration installs into the current account. It builds an icon overlay and a context-menu plugin that exposes the pin and unpin actions on individual files under `~/ProtonDrive`. The actions run in a separate process after you select them. Pin state is stored alongside the VFS cache. Pins are path-based, so pin a file again after moving or renaming it. Keeping pins uses disk space until unpinned.

Run `./tests/pin-cache.sh /path/to/rclone-protondrive` to check that a pinned file survives cleanup and remount, and that unpinning restores normal expiration.

## Release procedure

1. Update dependency pins with upstream sources and checksums.
2. Check that the rclone patch applies to the selected release. Review changes in VFS cache locking, writeback and handle lifetime before adapting it.
3. Rebuild, verify the checksum, and run the FUSE test and desktop checks.
4. Document the pinned versions and test coverage in the release notes. Attach both the AppImage and its checksum. Keep user configuration, logs, cache data and credentials out of the repository and release assets.

## Run the settings test

```bash
c++ -std=c++20 -Wall -Wextra -fPIC -o /tmp/protondrive-settings-test \
    tests/settings-toggle.cpp $(pkg-config --cflags --libs Qt6Widgets Qt6Test)
QT_QPA_PLATFORM=offscreen /tmp/protondrive-settings-test
```

# Building and releasing

## Build dependencies and inputs

Build on Linux x86-64 with Git, Bash, curl, Go 1.26 or later, a C++20 compiler, `qmake6`, Qt 6 Widgets, D-Bus and Concurrent development files, KF6 KIO and KCoreAddons development headers, pkg-config, desktop-file-utils, `rsvg-convert` (librsvg) and standard Linux utilities. Network access is required for the source archives, AppImage tooling and Go modules. Set `GO=/path/to/go` to use a Go toolchain outside PATH.

| Input | Pin |
| --- | --- |
| [rclone](https://github.com/rclone/rclone/tree/v1.76.1) | v1.76.1, commit `90b51bb9bccc1df9ab0edb9524b30345315ab00b`, plus the [patches](rclone-patches.md) |
| [go-proton-api](https://github.com/rclone/go-proton-api/tree/v1.0.4) and [Proton-API-Bridge](https://github.com/rclone/Proton-API-Bridge/tree/v1.0.5) | v1.0.4 and v1.0.5, the versions rclone v1.76.1 requires, checked against its `go.sum`, plus the [module patches](rclone-patches.md) |
| [Community wrapper](https://github.com/danslabs/protondrive-for-linux/tree/9f74ae53f47bd7a99304c2353f9d756e9cb91e78) | Commit `9f74ae53f47bd7a99304c2353f9d756e9cb91e78` |
| [Official Proton Drive CLI](https://proton.me/download/drive/cli/index.html) | 0.9.0 Linux x86-64, checked against the upstream SHA-512 |
| [appimagetool](https://github.com/AppImage/appimagetool/releases/tag/continuous) and [type2 runtime](https://github.com/AppImage/type2-runtime/releases/tag/continuous) | The SHA-256 values in the build script |

The upstream continuous download URLs can change. If a digest differs, review the new upstream version before updating the expected hash. The build is source-and-input pinned. Compiler, Qt, filesystem compression and metadata can still vary across build hosts, so matching checksums across independent builds are outside the scope of this script.

## GitHub Actions inputs

| Action | Pin |
| --- | --- |
| `actions/checkout` | v7.0.1, commit `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `actions/setup-go` | v7.1.0, commit `d8cbb8045d7f43706b9177cceb36c1f91a6644d5` |

See [Continuous integration](testing.md#continuous-integration) for the CI environments and checks.

## Produce an AppImage

```bash
./scripts/build-appimage.sh            # or: ./scripts/build-appimage.sh /some/empty/dir
cd dist
sha256sum -c PositronDrive-linux-x86_64.AppImage.sha256
./PositronDrive-linux-x86_64.AppImage --appimage-extract-and-run --versions
```

The builder stages the AppDir in a temporary directory and writes the AppImage, its checksum and its `.zsync` file to `dist/` (or the directory given as the first argument). It refuses to replace an existing artifact, so move previous builds away first (the maintainer keeps them under `dist/vX.Y.Z/`). It does not install the app or connect to a Proton account.

What the script does, in order:

1. Clones rclone at the pinned tag, checks the commit, applies the patches with `scripts/apply-rclone-patches.sh` (the six rclone patches in order, `git apply --check` first, then the `go-proton-api` and `Proton-API-Bridge` versions rclone's `go.sum` pins, patched under `third_party/` and used through a `go.mod` `replace`) and builds a static `rclone-protondrive` (`CGO_ENABLED=0`, `GOAMD64=v1`, version string `v1.76.1-positron-drive`).
2. Fetches the wrapper at the pinned commit and builds `protondrive`.
3. Downloads the official Proton CLI and its license and verifies their digests.
4. Copies `AppRun`, the controller, the unit, the desktop file and the short guide. Adds `X-AppImage-Version` to the AppDir copy of the desktop file.
5. Renders `app/positron-drive.svg`, `app/positron-drive-tray-light.svg` and `app/positron-drive-tray-dark.svg` into `usr/share/icons/hicolor/{16,22,24,32,48,64,128,256}x…/apps/NAME.png`, installs the SVG as `scalable`, and copies the 256 px PNG to the AppDir root, where appimagetool expects the icon named in the desktop file.
6. Copies licenses and corresponding sources. `usr/share/licenses` gets the project's own `LICENSE` (`positron-drive.txt`), rclone's `COPYING`, the Proton CLI's and the wrapper's licences, and, through `scripts/go-licenses.sh`, the notices of the Go standard library and of every module linked into `rclone-protondrive` and `protondrive` (`rclone-modules/`, `protondrive-modules/`, one folder per module and version). The build fails if a module has no licence file. `usr/share/source` gets the tray source, the patches and the wrapper source archive.
7. Compiles the tray against the host's Qt 6 with `POSITRON_DRIVE_VERSION` set for the About box, builds the Dolphin plugins (`scripts/build-dolphin-plugins.sh`), validates the desktop file and syntax-checks the shell scripts.
8. Downloads appimagetool and the runtime, verifies them, and builds the AppImage with update information (`gh-releases-zsync|Frerol|positron-drive|latest|PositronDrive-*x86_64.AppImage.zsync`), which also writes `PositronDrive-linux-x86_64.AppImage.zsync` with the zsyncmake bundled in appimagetool. Then writes the SHA-256.

The tray binary is dynamically linked to the build host's Qt 6. On hosts without a compatible Qt, `AppRun` falls back to KDialog or Zenity.

## The app icon

`app/positron-drive.svg` is the only source of the icon, original artwork: the spiral track a positron leaves in a cloud chamber, ending in the particle with a "+" for its charge, on a green rounded square (`#2FB679`→`#11704A` background, `#CDEFDD` track and particle, `#11704A` plus sign). The palette stays clear of Proton's purple identity, and the design borrows nothing from Proton or rclone. The tray uses monochrome versions in the style of KDE's Breeze tray icons, drawn on the 22 px grid: `app/positron-drive-tray-light.svg` (glyph `#232629`, for light colour schemes) and `app/positron-drive-tray-dark.svg` (glyph `#fcfcfc`, for dark ones). Change the three together. The tray paints its state circle over the tray icon's circle at run time (`stateIcon` in `app/tray.cpp`), and the Dolphin drive badges (`app/dolphin/drive-*-{light,dark}.svg`) and the Places icon (`app/dolphin/positron-drive-place.svg`) are drawn from the tray icon's shapes, so keep them in step when the tray icon changes. PNGs are generated at build time and are not committed. To change the icon, edit the SVG, preview it with `rsvg-convert -w 22 app/positron-drive.svg -o /tmp/icon.png` at tray size and at 256 px, and rebuild. The tray loads every size from the AppDir (see `appIcon()` in `app/tray.cpp`), so keep the size list in the build script and in `appIcon()` the same.

## Updating a pinned input

- **rclone:** follow [rclone patches § Porting](rclone-patches.md#porting-to-a-new-rclone-release).
- **Wrapper:** review the upstream diff (especially `configure --from-proton-cli-session` and its flags used by the controller), update `wrapper_commit` and the table above.
- **Proton CLI:** download the new version, verify it against Proton's published SHA-512, update the URL and digest in the script, and check `auth login` still works. Update the license digest if it changed.
- **AppImage tooling:** update the SHA-256 values after reviewing the new upstream build.

## Release procedure

The `version=` assignment at the top of `app/positron-drive-control` is the source of the app version. The build reads it using `bash app/positron-drive-control version` for the desktop metadata and the tray. At runtime, `AppRun` reads it from the bundled controller for `--versions` and the fallback About box.

1. Set `version` at the top of `app/positron-drive-control` to the new release (without the `v`), and `channel` to `beta` for a release candidate (`vX.Y.Z-rcN`) or `stable` for the final release; set it back to `beta` after a final release. Proton is told `external-drive-positron_drive@<version>-<channel>`, which its guidelines require to describe the build accurately (Proton accepts only lowercase letters and underscores in the name).
2. Update dependency pins with upstream sources and checksums.
3. Check that the rclone patches apply to the selected release. Review changes in VFS cache locking, writeback and handle lifetime before adapting them.
4. Rebuild, verify the checksum, and run the [automated tests and the manual checklist](testing.md).
5. Ask the maintainer before tagging or publishing. Releases are published on GitHub as `vX.Y.Z` with the AppImage, its `.sha256` and its `.zsync` attached (`gh release create vX.Y.Z dist/PositronDrive-linux-x86_64.AppImage dist/PositronDrive-linux-x86_64.AppImage.sha256 dist/PositronDrive-linux-x86_64.AppImage.zsync`). Publish the newest release, candidates included, as GitHub's latest release (`--latest`), so updaters offer it, and mark the previous one as a pre-release (`gh release edit vPREVIOUS --prerelease`). The `.zsync` is what AppImage updaters such as Gear Lever download to find and apply the update, so a release without it is not offered as an update.
6. Document the pinned versions and which tests ran in the release notes. Keep user configuration, logs, cache data and credentials out of the repository and release assets.

## Standalone patched rclone

`scripts/update-rclone.sh` is kept for people who use the patched rclone outside the AppImage:

```bash
./scripts/update-rclone.sh v1.76.1 --test-only   # build and test only
./scripts/update-rclone.sh v1.76.1               # also install to ~/.local/bin/rclone-protondrive
./scripts/update-rclone.sh --rollback            # restore the previous binary
```

Set `RCLONE_PROTONDRIVE_BIN_DIR` to install elsewhere. The new binary takes effect on the next mount. The AppImage does not use this binary; updating the AppImage requires rebuilding it.

## Dolphin integration

`scripts/build-appimage.sh` runs `scripts/build-dolphin-plugins.sh`, which builds the overlay and context-menu plugins against the build host's Qt 6 and KF6 into the AppDir. Build dependencies: the KF6 KIO and KCoreAddons development files and Qt 6 Gui, D-Bus and Concurrent, besides what the tray needs. Like the tray, the plugins need a host Qt and KF6 at least as new as the build host's, so build on the oldest base you want to support. See [Dolphin integration](dolphin-integration.md).

# Per-file cache eviction for Proton Drive

This project adds an rclone operation that frees the disk cache for one file **while Proton Drive stays mounted**. The file remains visible in the mounted folder and stored in Proton Drive. Opening it again fetches its content on demand. The operation preserves files that are in use or pending upload.

**AI disclosure.** This project was developed with generative AI assistance. Codex helped write the code, scripts, tests, and documentation. The mount test runs the compiled binary against temporary files in a real FUSE mount.

This is an independent project. The `vfs/evict-file` operation is available in the modified binary, installed locally as `rclone-protondrive`. The tested upstream version is **rclone v1.76.0**. See [patches/vfs-evict-file.patch](patches/vfs-evict-file.patch).

## Requirements

- Linux with access to `/dev/fuse` and `fusermount3`.
- Git, Bash, Python 3, and standard Linux utilities such as `findmnt` and `mountpoint`.
- A Go toolchain compatible with the selected rclone release's `go.mod`. For v1.76.0, use Go 1.26 or later.
- For an existing `protondrive` setup, the `protondrive` command and a configured `protondrive:` remote. The tests run without a Proton account.
- Dolphin and `kdialog` if you use the optional context-menu integration already installed on the original CachyOS setup.

## Build and install

From the repository root, use test-only mode to build the patched binary and check it in a temporary mount:

```bash
./scripts/update-rclone.sh v1.76.0 --test-only
```

To build, test, and install the binary at `~/.local/bin/rclone-protondrive`, run:

```bash
./scripts/update-rclone.sh v1.76.0
```

Installation runs under your user account. Set `GO=/path/to/go` to select a toolchain outside your PATH. Set `RCLONE_PROTONDRIVE_BIN_DIR` to use a different installation directory.

## Mount and free space

On the original CachyOS setup, mount with `protondrive-mount` and choose **Proton Drive — Liberar espaço** (Free up space) from the file's context menu in Dolphin. If the original rclone binary is running the mount, unmount once before starting the modified version.

On a new setup, you can use the modified binary directly. Configure the `protondrive:` remote first. This example exposes rclone's remote control through a Unix socket in a private directory. Keep that directory at mode `700`. The socket provides access to other rclone remote-control operations as well.

```bash
mkdir -p "$HOME/ProtonDrive"
install -d -m 700 "$XDG_RUNTIME_DIR/protondrive"
socket="$XDG_RUNTIME_DIR/protondrive/rc.sock"
~/.local/bin/rclone-protondrive mount protondrive: "$HOME/ProtonDrive" \
  --vfs-cache-mode full --daemon --rc --rc-no-auth --rc-addr "unix://$socket"

~/.local/bin/rclone-protondrive rc --unix-socket "$socket" \
  vfs/evict-file fs=protondrive: "file=Documents/Example.pdf"
```

Pass the path relative to the mount root in `file`. Keep the quotes around paths with spaces.

| Response | Meaning |
| --- | --- |
| `removed: true` | The cached content was removed. |
| `busy: true` | The file is open, closing, or pending upload. Close it or wait a few seconds, then try again. |
| Both values are `false` | There is no cached content to remove. |

The checkmark overlay on the original CachyOS setup is a separate Dolphin plugin. It updates the badge when the cache metadata changes. Opening the file again, including through a preview, can repopulate the cache.

## Update or roll back

1. Pick a stable upstream tag from the [rclone releases](https://github.com/rclone/rclone/releases).
2. Run `./scripts/update-rclone.sh vX.Y.Z --test-only` to check compatibility.
3. Run `./scripts/update-rclone.sh vX.Y.Z` to install the update.
4. Once any transfers finish, remount to load the new binary.

The updater downloads the selected tag, checks and applies the patch, builds the binary, and runs the FUSE test. It installs the new binary only after all checks pass. Replacement is atomic. The previous binary is saved at `~/.local/bin/rclone-protondrive.previous` by default. An existing mount continues running its current process until the next mount. The original `rclone` can be updated separately.

To restore the previous binary, run `./scripts/update-rclone.sh --rollback` and remount when convenient. The updater retains one previous version. If the patch, build, or test fails on a new upstream release, the installed binary remains available while you adapt the patch.

## How it works

The operation receives a relative path and uses the VFS instance that owns the mount. It protects the entry with the VFS cache's mutexes, rejects open or dirty entries, and removes the local data and metadata. It retains the in-memory entry so a concurrent open can reuse it and fetch the data again. The cloud file and its directory entry remain in place.

The action applies to both partially and fully cached files. It frees rclone's VFS disk cache. Manual copies, thumbnails created by other applications, and pages held in operating-system memory may still exist. The action does not securely erase data.

## Tests

The [FUSE test](tests/mount-cache.sh) mounts a temporary local directory with full caching and checks that:

- Open files and files pending upload are preserved.
- Eviction affects only the selected file and keeps the same mount ID.
- A subsequent read returns the original data, and eviction succeeds when there is no cached content left.
- Paths outside the mount root are rejected.

To test an existing binary, run `./tests/mount-cache.sh /path/to/rclone-protondrive`.

## License and upstream source

The base code comes from [rclone](https://github.com/rclone/rclone). The patch is distributed under the same [MIT license](LICENSE). This repository contains source patches, scripts, and documentation. The binaries and Proton account configuration stay on your machine.

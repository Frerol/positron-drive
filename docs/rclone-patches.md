# rclone patches

The suite builds rclone **v1.76.0** (commit `e982ff36668f5130d94b4f70409babb3d964df42`) with two patches, applied in this order:

| Patch | Adds |
| --- | --- |
| [`patches/vfs-evict-file.patch`](../patches/vfs-evict-file.patch) | rc call `vfs/evict-file` and `Cache.Evict` |
| [`patches/vfs-pin-file.patch`](../patches/vfs-pin-file.patch) | rc call `vfs/pin-file`, `Cache.SetPinned`, a persistent pin set, and pin checks in cleanup and eviction. Depends on the first patch |

The resulting binary reports its version as `v1.76.0-protondrive`.

## Remote-control API

Both calls follow rclone's usual VFS conventions: pass `fs=<remote>:` to pick the VFS when more than one exists. The suite always passes `fs=protondrive-suite:`. `file` is a path relative to the mount root, with `/` separators. `.`, absolute paths and paths with `..` are rejected with *expected a file path relative to the mount root*. Both calls fail with *disk cache is disabled* when the mount has no VFS cache.

### `vfs/evict-file`

```bash
rclone-protondrive rc --unix-socket "$XDG_RUNTIME_DIR/protondrive-suite/rc.sock" \
    vfs/evict-file fs=protondrive-suite: file="Folder/report.pdf"
```

| Result | Meaning |
| --- | --- |
| `{"removed": true, "busy": false}` | The cached data and metadata were deleted |
| `{"removed": false, "busy": false}` | The file had no cache entry (or no data file) |
| `{"removed": false, "busy": true}` | The entry is in use; nothing was changed |
| error *unpin the file before freeing its cache* | The path is pinned (added by the pin patch) |

An entry is **busy** when any of these hold: it has open handles, it is dirty (changes not yet uploaded), its close grace timer is running (`--vfs-handle-caching`), it is closing, it holds a file descriptor, accesses are pending, or it is being reset. Busy entries are never touched, so eviction cannot lose data that is not on the server.

Implementation (`vfs/vfscache/evict_file.go`): takes the cache lock and then the item lock, checks busy, removes the data file, clears the item's cached ranges and subtracts the freed bytes from the cache's usage, then removes the metadata file. The in-memory `Item` is kept, so a caller already holding it reopens the same object and repopulates the same entry. If removing the data file fails, metadata is left intact.

### `vfs/pin-file`

```bash
rclone-protondrive rc --unix-socket "$XDG_RUNTIME_DIR/protondrive-suite/rc.sock" --timeout 1h \
    vfs/pin-file fs=protondrive-suite: file="Folder/report.pdf" pinned=true
```

Returns `{"pinned": <the requested value>}`.

- `pinned=true` requires `--vfs-cache-mode full` and a regular file. It opens the file through the VFS and reads it to the end, which downloads every missing range, then marks it pinned before closing the handle. The call blocks until the download finishes, so give the rc client a long timeout. It fails with *the file is not fully cached* if the data is still incomplete.
- `pinned=false` removes the mark. The file then follows normal cleanup (`--vfs-cache-max-age`, `--vfs-cache-max-size`).
- Pinning or unpinning a path that already has that state is a no-op.

Implementation (`vfs/vfscache/pin_file.go` and changes to `cache.go`):

- Pins are a `map[string]bool` keyed by cache path and protected by the cache mutex.
- They are stored in `<cache dir>/vfsPins/<remote name>/<remote root>.json` (for the suite: `vfsPins/protondrive-suite.json`), mirroring the `vfs/` and `vfsMeta/` trees, so each remote has its own set and other tools such as the Dolphin plugin can find it. Writes go to a temporary file, are synced, then renamed. If saving fails, the in-memory state is rolled back.
- Pins are loaded when the cache is created, before it reloads its items, so a remount keeps them. A pin file saved by earlier builds under `vfsPins/<sha256 of the metadata root>.json` is migrated. An unreadable pin file is renamed to `….json.corrupt-<unix time>` and logged, and the mount starts with no pins instead of failing.
- `Cache.Rename` and `Cache.DirRename` move pins with renamed files and folders; `Cache.Remove` (a delete through the mount) drops the pin.
- `removeNotInUse` (age and size cleanup), `retryFailedResets` (out-of-space recovery) and `purgeClean` skip pinned items. `Evict` refuses them.

## Porting to a new rclone release

1. Read the rclone changelog for VFS cache changes: locking in `vfs/vfscache/cache.go` and `item.go`, writeback, handle lifetime, and the fields `Evict` reads (`opens`, `info.Dirty`, `graceTimer`, `closing`, `fd`, `pendingAccesses`, `beingReset`). A renamed or new "in use" state must be added to the busy check.
2. Check that both patches still apply: `./scripts/update-rclone.sh vX.Y.Z --test-only`. It clones the tag, applies the patches, builds, and runs `tests/mount-cache.sh` and `tests/pin-cache.sh` without installing anything.
3. If a patch no longer applies, port it on a clean checkout of the tag, keeping the same behaviour, and regenerate it with `git diff` (first patch from the tag, second from the tag plus the first).
4. Update `rclone_version` and `rclone_commit` in `scripts/build-appimage.sh` and the pin in [build.md](build.md), rebuild and run the [release checks](testing.md).

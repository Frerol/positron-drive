# rclone patches

The app builds rclone **v1.76.0** (commit `e982ff36668f5130d94b4f70409babb3d964df42`) with three patches, applied in this order:

| Patch | Adds |
| --- | --- |
| [`patches/vfs-evict-file.patch`](../patches/vfs-evict-file.patch) | rc call `vfs/evict-file` and `Cache.Evict` |
| [`patches/vfs-pin-file.patch`](../patches/vfs-pin-file.patch) | rc call `vfs/pin-file`, `Cache.SetPinned`, a persistent pin set, and pin checks in cleanup and eviction. Depends on the first patch |
| [`patches/vfs-offline.patch`](../patches/vfs-offline.patch) | Offline use of cached files: last known listings, fingerprint tolerance and the pin refresher. Depends on the second patch |
| [`patches/protondrive-keep-session.patch`](../patches/protondrive-keep-session.patch) | The Proton Drive backend keeps the saved session after a temporary error. Touches only `backend/protondrive`; applied last |

The resulting binary reports its version as `v1.76.0-positron-drive`.

## Remote-control API

Both calls follow rclone's usual VFS conventions: pass `fs=<remote>:` to pick the VFS when more than one exists. The app always passes `fs=positron-drive:`. `file` is a path relative to the mount root, with `/` separators. `.`, absolute paths and paths with `..` are rejected with *expected a file path relative to the mount root*. Both calls fail with *disk cache is disabled* when the mount has no VFS cache.

### `vfs/evict-file`

```bash
rclone-protondrive rc --unix-socket "$XDG_RUNTIME_DIR/positron-drive/rc.sock" \
    vfs/evict-file fs=positron-drive: file="Folder/report.pdf"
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
rclone-protondrive rc --unix-socket "$XDG_RUNTIME_DIR/positron-drive/rc.sock" --timeout 1h \
    vfs/pin-file fs=positron-drive: file="Folder/report.pdf" pinned=true
```

Returns `{"pinned": <the requested value>}`.

- `pinned=true` requires `--vfs-cache-mode full` and a regular file. It opens the file through the VFS and reads it to the end, which downloads every missing range, then marks it pinned before closing the handle. The call blocks until the download finishes, so give the rc client a long timeout. It fails with *the file is not fully cached* if the data is still incomplete, and with *pinned files would exceed the cache size limit* when `--vfs-cache-max-size` is set and the pinned files, this one included, would be larger than it (cleanup could never get under a limit that pinned files alone exceed).
- `pinned=false` removes the mark. The file then follows normal cleanup (`--vfs-cache-max-age`, `--vfs-cache-max-size`).
- Pinning or unpinning a path that already has that state is a no-op.
- `vfs/stats` reports `diskCache.bytesPinned`, the bytes the pinned files use in the cache, next to rclone's `bytesUsed`.

Implementation (`vfs/vfscache/pin_file.go` and changes to `cache.go`):

- Pins are a `map[string]bool` keyed by cache path and protected by the cache mutex.
- They are stored in `<cache dir>/vfsPins/<remote name>/<remote root>.json` (for the app: `vfsPins/positron-drive.json`), mirroring the `vfs/` and `vfsMeta/` trees, so each remote has its own set and other tools such as the Dolphin plugin can find it. Writes go to a temporary file, are synced, then renamed. If saving fails, the in-memory state is rolled back.
- Pins are loaded when the cache is created, before it reloads its items, so a remount keeps them. A pin file saved by earlier builds under `vfsPins/<sha256 of the metadata root>.json` is migrated. An unreadable pin file is renamed to `….json.corrupt-<unix time>` and logged, and the cache starts with no pins. (Without this, rclone disables the whole disk cache when the cache fails to load.)
- `Cache.Rename` and `Cache.DirRename` move pins with renamed files and folders; `Cache.Remove` (a delete through the mount) drops the pin.
- `removeNotInUse` (age and size cleanup), `retryFailedResets` (out-of-space recovery) and `purgeClean` skip pinned items. `Evict` refuses them.

## Keeping the session (`protondrive-keep-session.patch`)

When the backend starts, it builds a client from the session saved in the config (`client_uid`, `client_access_token`, `client_refresh_token`, `client_salted_key_pass`). Upstream, if that fails for **any** reason it clears the saved session and falls back to a username and password login. The app never stores the password (signing in through the official CLI leaves a placeholder), so one temporary error at mount time (no connection, *too many requests*, a refused request) forced the user to sign in again, and every retry sent the placeholder as a password.

The patch adds `dropCachedCredentials`: the session is cleared, and the password login tried, only when Proton rejects it (`*proton.APIError` with HTTP 401, or code 10013, *invalid refresh token*). For any other error the backend returns *couldn't initialize a new proton drive instance: …* and leaves the session in place, so the next attempt can use it. `TestDropCachedCredentials` in `backend/protondrive/protondrive_internal_test.go` covers both kinds of error. When porting, re-check `newProtonDrive` and the error types of `go-proton-api` and `Proton-API-Bridge`.

## Offline behaviour (`vfs-offline.patch`)

Upstream rclone is built for a connected remote. Three changes make cached and pinned files usable without a connection:

| Change | Upstream behaviour | Patched behaviour |
| --- | --- | --- |
| **Last known listing** (`vfs/dir.go`) | When a directory listing is older than `--dir-cache-time` (5 min by default), the next access re-lists it; if that fails, the access fails (`EIO`), even for fully cached files. Listings unused for twice that time are forgotten. | If a refresh fails and the directory was listed before, the last listing is kept, the error is logged (*Using the last directory listing … as refreshing it failed*), and the remote is retried after `min(30 s, --dir-cache-time)`. Listings are no longer forgotten by the cleanup timer. A directory never listed in this mount still needs the remote. |
| **Fingerprint tolerance** (`vfs/vfscache/item.go`, `offline.go`) | Opening a cached file compares the cache's fingerprint (`size,modtime,hash`) with the remote's. The Proton Drive backend fetches the hash over the network when the listing lacks it, and leaves it out when that fails, so the fingerprints differ and **the complete cached copy is deleted**. | A fingerprint that only lacks trailing parts counts as the same (`sameFingerprint`); the cached fingerprint is upgraded when the full one is available again. Unit-tested in `offline_test.go`. |
| **Pin refresher** (`vfs/pin_refresh.go`) | A pinned file that changed on the remote loses its cached copy the next time it is opened, and stays incomplete. | With `--vfs-cache-mode full`, every `--vfs-pin-refresh-interval` (30 min by default, `0` disables it; a new option added by the patch) a background task opens each pinned file (which compares it with the current listing and drops a stale copy) and downloads it again if it is no longer complete. It never unpins: a listing that looks empty because of a remote error must not drop pins. |

What still needs a connection: starting the mount (the Proton Drive backend signs in when it starts), folders never opened since the mount started, files never cached, and uploads (they wait in the cache).

## Porting to a new rclone release

1. Read the rclone changelog for VFS cache changes: locking in `vfs/vfscache/cache.go` and `item.go`, writeback, handle lifetime, and the fields `Evict` reads (`opens`, `info.Dirty`, `graceTimer`, `closing`, `fd`, `pendingAccesses`, `beingReset`). A renamed or new "in use" state must be added to the busy check.
2. Check that the patches still apply: `./scripts/update-rclone.sh vX.Y.Z --test-only`. It clones the tag, applies the patches, builds, and runs `tests/mount-cache.sh`, `tests/pin-cache.sh` and `tests/offline-cache.sh` without installing anything. Also run `go test ./vfs/... ./backend/protondrive/` in the patched tree.
3. If a patch no longer applies, port it on a clean checkout of the tag, keeping the same behaviour, and regenerate it with `git diff` (each patch from the tag plus the patches before it). For `vfs-offline.patch`, re-check `Dir._readDir`, `Dir.cacheCleanup`, `Item._checkObject` and `fs.Fingerprint`.
4. Update `rclone_version` and `rclone_commit` in `scripts/build-appimage.sh` and the pin in [build.md](build.md), rebuild and run the [release checks](testing.md).

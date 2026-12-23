# rclone patches

The app builds rclone **v1.76.1** (commit `90b51bb9bccc1df9ab0edb9524b30345315ab00b`) with six rclone patches, applied in this order, and four patches for two Go modules its Proton Drive backend uses (two each, also applied in order). [`scripts/apply-rclone-patches.sh`](../scripts/apply-rclone-patches.sh) applies them all; the build, `update-rclone.sh` and CI use it.

| Patch | Adds |
| --- | --- |
| [`patches/vfs-evict-file.patch`](../patches/vfs-evict-file.patch) | rc call `vfs/evict-file` and `Cache.Evict` |
| [`patches/vfs-pin-file.patch`](../patches/vfs-pin-file.patch) | rc call `vfs/pin-file`, `Cache.SetPinned`, a persistent pin set, pin checks in cleanup and eviction, and `unpin=true` for `vfs/evict-file` (`Cache.EvictUnpin`). Depends on the first patch |
| [`patches/vfs-offline.patch`](../patches/vfs-offline.patch) | Offline use of cached files: persistent folder listings, fingerprint tolerance, event-triggered refresh of present pins and periodic confirmation of remote deletions. Preserves access to the cached copy after a failed file rename. Depends on the second patch |
| [`patches/protondrive-keep-session.patch`](../patches/protondrive-keep-session.patch) | The Proton Drive backend keeps the saved session after a temporary error, reports startup and session state, and can start without a connection. Touches only `backend/protondrive` |
| [`patches/protondrive-change-notify.patch`](../patches/protondrive-change-notify.patch) | `ChangeNotify` for the Proton Drive backend: follows Drive events, monitors and reports lost connections, fails remote operations promptly and limits the wait for downloads on a dead connection. Touches only `backend/protondrive`; needs the two module patches below |
| [`patches/mount-type.patch`](../patches/mount-type.patch) | `rclone mount` uses the FUSE type `fuse.positron-rclone` instead of `fuse.rclone`. KDE's Solid lists `fuse.rclone` mounts under *Remote* in Dolphin, with an *Unmount* action that bypasses the app's check for pending uploads, and records every one it sees in the user's places file, test mounts included. rclone's own `CheckMountReady` (`--daemon`) needs "rclone" in the type, so the name keeps it. Independent of the other patches. Checked by `tests/mount-cache.sh` |

| Module patch | For | Adds |
| --- | --- | --- |
| [`patches/go-proton-api-drive-events.patch`](../patches/go-proton-api-drive-events.patch) | `github.com/rclone/go-proton-api` v1.0.4 | Fixes the paging of `GetVolumeEvent` and `GetShareEvent`, which requested the second page again and again and returned a stale event ID. Test: `TestDriveEventPaging` |
| [`patches/proton-api-bridge-drive-events.patch`](../patches/proton-api-bridge-drive-events.patch) | `github.com/rclone/Proton-API-Bridge` v1.0.5 | `GetLatestVolumeEventID` and `GetVolumeEvents`, which also drop the links the events name from the Bridge's link cache. Inactive folders also return a listing error |
| [`patches/go-proton-api-block-verifier.patch`](../patches/go-proton-api-block-verifier.patch) | `github.com/rclone/go-proton-api` v1.0.4, after its events patch | The `Verifier` of each uploaded block, `GetRevisionVerification` and `VerificationToken`. Test: `TestVerificationToken` |
| [`patches/proton-api-bridge-block-verifier.patch`](../patches/proton-api-bridge-block-verifier.patch) | `github.com/rclone/Proton-API-Bridge` v1.0.5, after its events patch | Sends the block verifier with every upload. Test: `TestBlockVerifier` |

`scripts/apply-rclone-patches.sh` copies each module once and applies its patches in the order the table lists them.

### Block verifier (the `block-verifier` module patches)

Proton refuses a block upload without a verifier with *400 POST /drive/blocks: You are using an outdated version of the app. Please update to upload this file. (Code=2000)*, whatever the app version (Proton's answer in [ProtonDriveApps/sdk#74](https://github.com/ProtonDriveApps/sdk/issues/74)). Every file upload failed this way from 2026-12-02 on. The patches follow the official SDK (`blockVerifier.ts` and `cryptoService.ts`): before the first block of a draft revision, the Bridge asks for its verification data (`GET /drive/v2/volumes/{volume}/links/{link}/revisions/{revision}/verification`, one request per upload), decrypts the returned content key packet with the file's node key, checks that each encrypted block decrypts with that key (a corrupted block or a wrong key fails the upload with `ErrBlockVerificationFailed` instead of storing bad data), and sends `Verifier.Token`: the verification code XOR the start of the encrypted block, padded with zeros. On 2026-12-02 the maintainer's account confirmed new files (empty, one block, three blocks), a new revision of an existing file and an upload through a mount, each read back identical.

The script takes each module at the version rclone's `go.mod` requires (the Go command checks it against `go.sum`), copies it to `third_party/` in the rclone checkout, patches it there and points a `go.mod` `replace` at it. It stops when rclone requires another version of a module, so a patch is never applied to code it was not written for.

The resulting binary reports its version as `v1.76.1-positron-drive`.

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

With `unpin=true` (added by the pin patch), a pinned file is freed too, and the result also has `unpinned`:

```bash
rclone-protondrive rc --unix-socket "$XDG_RUNTIME_DIR/positron-drive/rc.sock" \
    vfs/evict-file fs=positron-drive: file="Folder/report.pdf" unpin=true
```

| Result | Meaning |
| --- | --- |
| `{"removed": true, "busy": false, "unpinned": true}` | The pin was dropped, then the cached data and metadata were deleted |
| `{"removed": …, "busy": false, "unpinned": false}` | The file was not pinned: as without `unpin` |
| `{"removed": false, "busy": true, "unpinned": false}` | The entry is in use; nothing was changed, and a pinned file stays pinned |
| an error from saving the pin list | Nothing was changed: the pin is kept in memory and on disk, and the copy is not touched |

Both checks run in one call, under the cache lock and then the item lock, so a file is never left unpinned but still busy: the busy check comes first, then the pin is dropped and saved atomically, and only then the copy is removed. A pin without a cache entry is just dropped. Without `unpin`, the call keeps refusing a pinned file and returns only `removed` and `busy`. `TestRcEvictFileUnpin` covers the refusal without `unpin`, a busy kept file, a pin list that cannot be saved, an idle kept file and a file neither kept nor cached; `tests/pin-cache.sh` checks a kept file held open and then freed on a FUSE mount.

An entry is **busy** when any of these hold: it has open handles, it is dirty (changes not yet uploaded), its close grace timer is running (`--vfs-handle-caching`), it is closing, it holds a file descriptor, accesses are pending, or it is being reset. Busy entries are never touched, so eviction cannot lose data that is not on the server.

Implementation (`vfs/vfscache/evict_file.go`): takes the cache lock and then the item lock, checks busy, removes the data file, clears the item's cached ranges and subtracts the freed bytes from the cache's usage, then removes the metadata file. The in-memory `Item` is kept, so a caller already holding it reopens the same object and repopulates the same entry. If removing the data file fails, metadata is left intact.

### `vfs/pin-file`

```bash
rclone-protondrive rc --unix-socket "$XDG_RUNTIME_DIR/positron-drive/rc.sock" --timeout 1h \
    vfs/pin-file fs=positron-drive: file="Folder/report.pdf" pinned=true
```

Returns `{"pinned": <the requested value>}`.

- `pinned=true` requires `--vfs-cache-mode full` and a regular file. It opens the file through the VFS and reads it to the end, which downloads every missing range, then marks it pinned before closing the handle. The call blocks until the download finishes, so give the rc client a long timeout. It fails with *the file is not fully cached* if the data is still incomplete, and with *pinned files would exceed the cache size limit* when `--vfs-cache-max-size` is set and the pinned files, this one included, would be larger than it (cleanup could never get under a limit that pinned files alone exceed). The limit is checked with the file's size **before** the download (`CheckPinFits`), and again with the space it really uses before marking it pinned: downloading a file that cannot fit pushed the cache over the limit, and cleanup could reset the open file meanwhile, which made the call fail with *not fully cached* instead (seen once in CI, 2026-12-03). `TestRcPinFileOverLimit` checks that such a file is refused without being downloaded.
- `pinned=false` removes the mark. The file then follows normal cleanup (`--vfs-cache-max-age`, `--vfs-cache-max-size`).
- Pinning or unpinning a path that already has that state is a no-op.
- `vfs/stats` reports `diskCache.bytesPinned`, the bytes the pinned files use in the cache, next to rclone's `bytesUsed`.

Implementation (`vfs/vfscache/pin_file.go` and changes to `cache.go`):

- Pins are a `map[string]bool` keyed by cache path and protected by the cache mutex.
- They are stored in `<cache dir>/vfsPins/<remote name>/<remote root>.json` (for the app: `vfsPins/positron-drive.json`), mirroring the `vfs/` and `vfsMeta/` trees, so each remote has its own set and other tools such as the Dolphin plugin can find it. Writes go to a temporary file, are synced, then renamed. If saving fails, the in-memory state is rolled back.
- Pins are loaded when the cache is created, before it reloads its items, so a remount keeps them. A pin file saved by earlier builds under `vfsPins/<sha256 of the metadata root>.json` is migrated. An unreadable pin file is renamed to `….json.corrupt-<unix time>` and logged, and the cache starts with no pins. (Without this, rclone disables the whole disk cache when the cache fails to load.)
- `Cache.Rename` and `Cache.DirRename` move pins with renamed files and folders; `Cache.Remove` (a delete through the mount) drops the pin.
- `removeNotInUse` (age and size cleanup), `retryFailedResets` (out-of-space recovery) and `purgeClean` skip pinned items. `Evict` refuses them; `EvictUnpin` drops the pin only when the file is not busy.

## Keeping the session (`protondrive-keep-session.patch`)

When the backend starts, it builds a client from the session saved in the config (`client_uid`, `client_access_token`, `client_refresh_token`, `client_salted_key_pass`). Upstream, if that fails for **any** reason it clears the saved session and falls back to a username and password login. The app never stores the password (signing in through the official CLI leaves a placeholder), so one temporary error at mount time (no connection, *too many requests*, a refused request) forced the user to sign in again, and every retry sent the placeholder as a password.

The patch adds `dropCachedCredentials`: the session is cleared, and the password login tried, only when Proton rejects it (`*proton.APIError` with HTTP 401, or code 10013, *invalid refresh token*). For any other error the backend returns *couldn't initialize a new proton drive instance: …* and leaves the session in place, so the next attempt can use it. `TestDropCachedCredentials` in `backend/protondrive/protondrive_internal_test.go` covers both kinds of error. When porting, re-check `newProtonDrive` and the error types of `go-proton-api` and `Proton-API-Bridge`.

The backend also reports `ok` when startup succeeds, `offline` for a `proton.NetError`, URL or network error (including timeouts), `signin` for a rejected session, and `failed` for other startup errors. While running, the SDK's deauthentication callback and API errors that confirm a rejection report `signin`. The backend writes through a temporary file in the destination directory and renames it over the state file. It writes only when `POSITRON_DRIVE_BACKEND_STATE` is set. A plain environment variable keeps the mount source exactly `positron-drive:`; rclone backend overrides change the remote's name.

### Starting without a connection

With `POSITRON_DRIVE_OFFLINE_START=1`, a saved session and the drive's root as the remote path, a startup that fails with an `offline` error does not fail `NewFs`. The backend logs *Can't reach Proton Drive, starting read-only and connecting in the background*, reports `offline`, and returns an `Fs` that is not connected: every operation returns *not connected to Proton Drive yet* and `WritesBlocked` returns true, so the VFS serves saved listings and cached files read-only (see [Offline behaviour](#offline-behaviour-vfs-offlinepatch)). A background task then builds the client again with the saved session, 15 s after the start and then at doubling intervals up to 2 min. Once it works, it sets up the client and the directory cache, lets operations through, logs *Connected to Proton Drive* and reports `ok`; `ChangeNotify` then reads the latest event and notifies the root, because changes made while offline were never read as events. Until then it reports `offline` and retries after each failed attempt, regardless of the error. If the saved session is missing or Proton rejects it, the task reports `signin` and stops. On rejection, `dropCachedCredentials` clears the session as at startup. Without the variable, or if the initial error does not qualify as `offline`, startup fails as before. `TestOfflineStart` and `TestChangeNotifyWaitsForConnection` cover it without an account, and `tests/offline-cache.sh` mounts the backend with a proxy that refuses every connection.

## Offline behaviour (`vfs-offline.patch`)

Upstream rclone is built for a connected remote. These changes make cached and pinned files usable without a connection:

| Change | Upstream behaviour | Patched behaviour |
| --- | --- | --- |
| **Last known listing** (`vfs/dir.go`) | When a directory listing is older than `--dir-cache-time` (5 min by default), the next access re-lists it; if that fails, the access fails (`EIO`), even for fully cached files. Listings unused for twice that time are forgotten. | If a refresh fails and the directory was listed before, the last listing is kept, the error is logged (*Using the last directory listing … as refreshing it failed*), and the remote is retried after `min(30 s, --dir-cache-time)`. Listings are no longer forgotten by the cleanup timer. If the remote listing fails and there is no listing in memory, the VFS tries the saved listing and logs its use at info level. |
| **Fingerprint tolerance** (`vfs/vfscache/item.go`, `offline.go`) | Opening a cached file compares the cache's fingerprint (`size,modtime,hash`) with the remote's. The Proton Drive backend fetches the hash over the network when the listing lacks it, and leaves it out when that fails, so the fingerprints differ and **the complete cached copy is deleted**. | A fingerprint that only lacks trailing parts counts as the same (`sameFingerprint`); the cached fingerprint is upgraded when the full one is available again. Unit-tested in `offline_test.go`. |
| **Failed rename** (`vfs/file.go`) | A file takes its new name before the remote renames it. If that fails, for example without a connection, it keeps the new name internally, no longer finds its cached copy, and cannot be read offline. | The file gets its old name and folder back (`TestFileRenameFailedKeepsFile`). |
| **Pin refresher** (`vfs/pin_refresh.go`) | A pinned file that changed on the remote loses its cached copy the next time it is opened, and stays incomplete. | With `--vfs-cache-mode full`, a background task runs every `--vfs-pin-refresh-interval` (30 min by default, `0` disables pin refresh). Each periodic round opens every pinned file (which compares it with the current listing and drops a stale copy) and downloads it again if it is no longer complete. Three confirmed missing rounds remove the pin and return the cached copy to normal cleanup. |

Only the periodic round checks apparently missing paths with the backend's `List` method, bypassing the VFS directory cache. It reuses each direct listing within that round. If the parent returns `fs.ErrorDirNotFound`, the nearest ancestor it can list successfully must omit the next path component. Proton Drive treats a cached inactive folder as missing so that the refresher still needs a successful ancestor listing. Other listing errors and stale VFS listings do not confirm a deletion. Presence resets the count, and an inconclusive round leaves it alone. The count lives in memory and starts over at mount startup. The refresher uses the ordinary atomic pin write with rollback and logs successful removals at info level. It skips deletion confirmation on rclone's local backend because that backend can omit entries on error while returning a successful listing.

For any backend that supports `ChangeNotify`, the full-cache VFS with pin refresh enabled batches notifications for two seconds. A directory event covers that folder and its subfolders. A file event covers the immediate parent folder. A root event covers every pin. The worker marks affected pin folders stale as needed, then reopens present kept files and downloads changed copies. A missing file is skipped without a direct confirmation listing. Event rounds leave the confirmation count unchanged. The same worker keeps the 30-minute periodic schedule, which also covers missed events. `TestPinRefreshChangeNotify` exercises folder scope, batching and the separation from periodic absence checks with a test backend.

With `POSITRON_DRIVE_CHANGED_DIRS` set (`control serve` sets it), every change notification also appends the folder it changes (the folder itself for a directory, its parent for a file; the root as an empty path), relative to the root and NUL-terminated, to the named file, one write per record. Past 64 KiB the next record starts the file afresh. A reader such as the Dolphin plugin follows it to reload open views, as a FUSE mount sends no file system notification for remote changes. Errors only log at debug level. `TestChangedDirsFromChangeNotify` and `TestChangedDirsLimit` cover it.

### Saved folder listings

For the app's full-cache, unfiltered mount, successful listings replace snapshots in `<cache dir>/vfsDirs/<remote>/<SHA-256 of the remote identity>/<SHA-256 of the folder path>.json`. Each snapshot stores its path and the names, types, sizes and modification times of its entries. Size and modification time are the metadata parts of rclone's fingerprint. Saving a listing does not make a hash request for every file. The file cache retains its existing fingerprints and cached ranges.

Snapshots use a temporary 0600 file in the same directory, followed by a sync and an atomic rename. Typical entries take about 70–120 bytes each, depending on the length of the name, plus filesystem allocation overhead. Each remote root keeps up to 4,096 snapshots and 32 MiB of JSON, with a 4 MiB limit per listing. Cleanup prefers the folders of kept files and their ancestors, then retains newer snapshots before older ones. Removing the app's cache or data also removes the saved listings.

Pinning and the pin refresher fill missing snapshots for the file's folder and its ancestors. Successful moves and deletes through the mount update the parent snapshots, move the saved subtree to its new path, or remove it. A successful parent listing that no longer contains a folder removes its saved subtree. Drive events mark the in-memory view stale so the next successful listing can replace the saved copy. Only direct backend listings can confirm a pin's absence.

Files reconstructed from disk use metadata-only objects. Remote reads of uncached ranges, renames, deletes and remote metadata changes via these objects return an error. A saved object cannot invalidate a cached copy or replace its fingerprint. Editing a fully cached file or explicitly truncating it uses the ordinary dirty cache. Before writeback, rclone resolves the current backend object by path. A lookup failure keeps the upload queued. A confirmed missing object follows the normal creation path. The lookup requirement is saved with dirty cache metadata so it also applies after a restart. A non-truncating write that needs unavailable file content fails before accepting data.

A backend can tell the VFS that it cannot change its remote yet with a `WritesBlocked() bool` method. While it returns true, every change the VFS checks against `--read-only` fails with `EROFS` instead: creating, writing, truncating, renaming and removing files and folders, and setting times. Nothing is queued for upload. Reads, saved listings and the cache work as usual. `TestWritesBlockedUntilConnected` covers it. The Proton Drive backend implements the method for an offline start (see [Keeping the session](#keeping-the-session-protondrive-keep-sessionpatch)).

Folders without a listing, uncached file content and pending uploads need a connection.

## Change notifications (`protondrive-change-notify.patch` and the module patches)

Upstream, the Proton Drive backend has no `ChangeNotify`, so a mount sees changes made elsewhere only when a folder's listing is older than `--dir-cache-time` and is used again. Proton asks clients to follow Drive events instead.

With the patch, rclone's VFS calls `ChangeNotify` once per mount. It reads the latest event ID of the volume that holds the main share, then every `--poll-interval` (1 min by default) asks for the events after it (`GET /drive/volumes/{id}/events/{eventID}`, all pages) and moves on to the returned ID. `changedDirs` turns the events into folder paths for the VFS, which marks those folders (and the folders holding them) as stale, so their next use lists them again:

- A link whose parent folder is known (in the backend's `DirCache`) refreshes that folder.
- A known folder that changed refreshes its path and its parent. When it was deleted, renamed or moved, its path and those below it are dropped from the `DirCache`; the root keeps its ID.
- A listed file that moved also refreshes its old folder, which the backend remembers for each file it listed.
- Links in folders not listed in this mount are ignored: those folders are listed afresh when used.
- `Refresh` (Proton lost the event history) clears the backend's `DirCache` and notifies the VFS root.

An error, for example while offline, keeps the last event ID, so the changes are read once Proton can be reached again; it keeps the listings and cached files. With `POSITRON_DRIVE_BACKEND_STATE`, `connectionWatch` also reports a lost connection: `watchRoute` looks for a default route every 2 s (connecting a UDP socket, which sends nothing) and writes `disconnected` when it goes away; when it returns, the events are read at once if polling is enabled. For a network that is up but does not reach Proton, a failed request is repeated 5 s later instead of at the next poll, and a second failure in a row writes `disconnected`. Any answer from Proton writes `ok` again (or `signin`). While the connection is lost, remote listings, object lookups, uncached hashes and remote mutations guarded by `checkReachable` fail at once. Cached hashes remain available. The VFS answers from its listings and cache and still accepts and queues file writes. After 10 s (`lostGrace`) the `GET` requests already waiting are ended and file contents are no longer asked for, so a short interruption does not fail a file being read. Other requests are never ended early. The transport also pings an HTTP/2 connection after 15 s of silence and closes it when no answer comes within 30 s: otherwise a request on a connection whose network went away waits for minutes. Requests are not given a deadline, because cancelling the one that renews the session could lose it. `TestConnectionWatch`, `TestConnectionWatchRoute`, `TestTransportDropsDeadConnection`, `TestOperationsFailWhileConnectionLost` and `TestLostConnectionEndsRequests` cover this. A confirmed session rejection follows the same sign-in handling as other backend operations. Events for the mount's own changes can also lead to a listing when a known folder is used or contains pins. `TestChangedDirs` covers the cases above.

The automated tests run without an account. On 2026-12-01 the maintainer's account confirmed it against Proton ([roadmap item 17](roadmap.md#17-event-based-sync)): the volume events endpoint answers for `MainShare.VolumeID`, and new folders and files, a file renamed, moved to another folder or replaced by a new version, a folder renamed and a folder deleted each showed up at the next poll, with no event errors. The root is often notified along with a changed folder, which costs one root listing when it is next used.

## Porting to a new rclone release

1. Read the rclone changelog for VFS cache changes: locking in `vfs/vfscache/cache.go` and `item.go`, writeback, handle lifetime, and the fields `Evict` reads (`opens`, `info.Dirty`, `graceTimer`, `closing`, `fd`, `pendingAccesses`, `beingReset`). A renamed or new "in use" state must be added to the busy check.
2. Check that the patches still apply: `./scripts/update-rclone.sh vX.Y.Z --test-only`. It clones the tag, applies the patches, builds, and runs `tests/mount-cache.sh`, `tests/pin-cache.sh` and `tests/offline-cache.sh` without installing anything. Also run `go test ./vfs/... ./backend/protondrive/` in the patched tree.
3. If a patch no longer applies, port it on a clean checkout of the tag, keeping the same behaviour, and regenerate it with `git diff` (each patch from the tag plus the patches before it). For `vfs-offline.patch`, re-check `Dir._readDir`, `Dir.cacheCleanup`, `Item._checkObject` and `fs.Fingerprint`.
   If rclone requires a new version of `go-proton-api` or `Proton-API-Bridge`, the script says so. Check whether upstream fixed the paging, added events access or sends the block verifier (then drop that patch), otherwise port the module patch on a copy of the new version (`go mod download -json MODULE@VERSION` gives its folder), regenerate it with `git diff`, and update the version in the script's module list.
4. Update `rclone_version` and `rclone_commit` in `scripts/build-appimage.sh` and the pin in [build.md](build.md), rebuild and run the [release checks](testing.md).

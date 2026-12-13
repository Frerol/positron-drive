#!/usr/bin/env bash
set -euo pipefail
rclone=$(realpath "$1")
root=$(mktemp -d)
socket="$root/rc.sock"
mount="$root/mount"
cache="$root/cache"
mkdir -p "$mount" "$root/remote" "$cache"
cleanup() {
    if mountpoint -q "$mount"; then fusermount3 -u "$mount" || return; fi
    rm -rf -- "$root"
}
trap cleanup EXIT

start_mount() {
    "$rclone" mount "$root/remote" "$mount" --config /dev/null --cache-dir "$cache" \
        --daemon --daemon-wait 12s --log-file "$root/mount.log" --vfs-cache-mode full \
        --vfs-handle-caching 0s --vfs-cache-max-age 2s --vfs-cache-poll-interval 200ms \
        --rc --rc-no-auth --rc-addr "unix://$socket" "$@" || { cat "$root/mount.log"; return 1; }
}
call() { "$rclone" rc --unix-socket "$socket" "$@"; }
contains() { [[ -n $(find "$cache/vfs" -type f -name "$1" -print -quit) ]]; }
await_eviction() {
    for attempt in {1..40}; do
        if ! contains "$1"; then return; fi
        sleep .2
    done
    printf 'The file did not expire from the cache.\n' >&2
    return 1
}
printf 'pinned bytes\n' > "$root/remote/pinned"
printf 'ordinary bytes\n' > "$root/remote/ordinary"
start_mount
call vfs/pin-file file=pinned pinned=true | python3 -c 'import json,sys; assert json.load(sys.stdin)["pinned"]'
contains pinned
cat "$mount/ordinary" >/dev/null
contains ordinary
await_eviction ordinary
contains pinned
if call vfs/evict-file file=pinned >/dev/null 2>&1; then exit 1; fi
fusermount3 -u "$mount"
for attempt in {1..40}; do
    if ! call rc/list >/dev/null 2>&1; then break; fi
    sleep .2
done
if [[ -S "$socket" ]]; then rm -f -- "$socket"; fi
start_mount
sleep 3
contains pinned
call vfs/pin-file file=pinned pinned=false | python3 -c 'import json,sys; assert not json.load(sys.stdin)["pinned"]'
await_eviction pinned
test -f "$root/remote/pinned"

# Pins live at a predictable path and follow renames and deletes made through the mount.
pins="$cache/vfsPins/local$root/remote.json"
pinned_set() { python3 -c 'import json,sys; print(" ".join(sorted(json.load(open(sys.argv[1])))))' "$pins"; }
call vfs/pin-file file=pinned pinned=true >/dev/null
test "$(pinned_set)" = pinned
mv "$mount/pinned" "$mount/moved"
test "$(pinned_set)" = moved
if call vfs/evict-file file=moved >/dev/null 2>&1; then exit 1; fi
mkdir "$mount/folder"
cp "$mount/ordinary" "$mount/folder/inner"
for attempt in {1..40}; do
    if call vfs/pin-file file=folder/inner pinned=true >/dev/null 2>&1; then break; fi
    sleep .5
done
test "$(pinned_set)" = "folder/inner moved"
mv "$mount/folder" "$mount/renamed"
test "$(pinned_set)" = "moved renamed/inner"
rm "$mount/moved"
test "$(pinned_set)" = renamed/inner

# An unreadable pin file is moved aside instead of stopping the mount.
fusermount3 -u "$mount"
for attempt in {1..40}; do
    if ! call rc/list >/dev/null 2>&1; then break; fi
    sleep .2
done
rm -f -- "$socket"
printf 'not json' > "$pins"
start_mount
test -n "$(find "$cache/vfsPins" -name 'remote.json.corrupt-*' -print -quit)"
call vfs/evict-file file=renamed/inner >/dev/null   # no longer refused as pinned

# With --vfs-cache-max-size, the pinned files together must fit in the limit,
# and vfs/stats reports how much of the cache they use.
stop_mount() {
    fusermount3 -u "$mount"
    for attempt in {1..40}; do
        if ! call rc/list >/dev/null 2>&1; then break; fi
        sleep .2
    done
    rm -f -- "$socket"
}
stop_mount
head -c 3000 /dev/zero > "$root/remote/first"
head -c 3000 /dev/zero > "$root/remote/second"
start_mount --vfs-cache-max-size 5000B
pinned_bytes() { call vfs/stats | python3 -c 'import json,sys; print(json.load(sys.stdin)["diskCache"]["bytesPinned"])'; }
call vfs/pin-file file=first pinned=true >/dev/null
test "$(pinned_bytes)" = 3000
if result=$(call vfs/pin-file file=second pinned=true 2>&1); then
    printf 'Pinning past the cache size limit was not refused.\n' >&2
    exit 1
fi
[[ "$result" == *'pinned files would exceed the cache size limit'* ]] ||
    { printf 'Unexpected error: %s\n' "$result" >&2; exit 1; }
test "$(pinned_set)" = first
call vfs/pin-file file=first pinned=false >/dev/null
call vfs/pin-file file=second pinned=true >/dev/null
test "$(pinned_bytes)" = 3000
# vfs/evict-file with unpin=true frees a kept file in one step, but never while it is open.
field() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["removed"], d["busy"], d["unpinned"])'; }
exec {held}<"$mount/second"
head -c 1 <&"$held" >/dev/null
test "$(call vfs/evict-file file=second unpin=true | field)" = 'False True False'
test "$(pinned_set)" = second
contains second
exec {held}<&-
for attempt in {1..40}; do
    result=$(call vfs/evict-file file=second unpin=true | field)
    if [[ "$result" != 'False True False' ]]; then break; fi
    sleep .2
done
test "$result" = 'True False True'
test -z "$(pinned_set)"
if contains second; then printf "The freed file is still cached.\n" >&2; exit 1; fi
test -f "$root/remote/second"
printf '%s\n' 'Pinning keeps the full cached file across cleanup and remount, follows renames and deletes, and survives a corrupt pin file. Unpinning restores normal cleanup. Pins must fit in the cache size limit. Freeing a kept file drops its pin, never while it is open.'

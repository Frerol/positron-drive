#!/bin/bash
set -euo pipefail
rclone=$1
root=$(mktemp -d)
sock="$root/rc.sock"
mount="$root/mount"
mkdir "$mount" "$root/remote" "$root/cache"
log="$root/mount.log"
cleanup() {
    if mountpoint -q "$mount"; then fusermount3 -u "$mount" || return; fi
    rm -rf -- "$root"
}
trap cleanup EXIT
printf 'offline test\n' > "$root/remote/test file"
printf 'leave cached\n' > "$root/remote/other"
"$rclone" mount "$root/remote" "$mount" --config /dev/null --cache-dir "$root/cache" \
    --daemon --daemon-wait 12s --log-file "$log" --vfs-cache-mode full --vfs-handle-caching 0s \
    --vfs-write-back 12s --rc --rc-no-auth --rc-addr "unix://$sock" || { cat "$log"; exit 1; }
mounted=$(findmnt -n -o ID --mountpoint "$mount")
# The FUSE type keeps "rclone" (rclone's mount check needs it) but is not
# fuse.rclone, which KDE lists as a network share with its own Unmount action.
test "$(findmnt -n -o FSTYPE --mountpoint "$mount")" = fuse.positron-rclone ||
    { printf 'Unexpected FUSE type: %s\n' "$(findmnt -n -o FSTYPE --mountpoint "$mount")" >&2; exit 1; }
evict() { "$rclone" rc --unix-socket "$sock" vfs/evict-file "file=$1"; }
exec 8<"$mount/test file"
cat <&8 > /dev/null
cat "$mount/other" > /dev/null
evict 'test file' | python3 -c 'import json,sys; assert json.load(sys.stdin) == {"busy":True,"removed":False}'
exec 8<&-
evict 'test file' | python3 -c 'import json,sys; assert json.load(sys.stdin) == {"busy":False,"removed":True}'
test "$(findmnt -n -o ID --mountpoint "$mount")" = "$mounted"
test "$(find "$root/cache/vfs" -type f -name 'test file' | wc -l)" -eq 0
test "$(find "$root/cache/vfs" -type f -name other | wc -l)" -eq 1
cmp "$root/remote/test file" "$mount/test file"
evict 'test file' >/dev/null
evict 'test file' | python3 -c 'import json,sys; assert json.load(sys.stdin) == {"busy":False,"removed":False}'
if evict '../test file' >/dev/null 2>&1; then exit 1; fi
printf 'pending upload\n' > "$mount/new"
evict new | python3 -c 'import json,sys; assert json.load(sys.stdin) == {"busy":True,"removed":False}'
for attempt in $(seq 1 30); do
    if test -f "$root/remote/new" && cmp -s "$root/remote/new" "$mount/new"; then
        printf 'FUSE checks passed: selective eviction, continuous mount, subsequent read, and protection for open or pending uploads.\n'
        exit 0
    fi
    sleep 1
done
cat "$log"
exit 1

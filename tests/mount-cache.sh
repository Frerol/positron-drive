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
printf 'offline test\n' > "$root/remote/arquivo teste"
printf 'leave cached\n' > "$root/remote/outro"
"$rclone" mount "$root/remote" "$mount" --config /dev/null --cache-dir "$root/cache" \
    --daemon --daemon-wait 12s --log-file "$log" --vfs-cache-mode full --vfs-handle-caching 0s \
    --vfs-write-back 12s --rc --rc-no-auth --rc-addr "unix://$sock" || { cat "$log"; exit 1; }
mounted=$(findmnt -n -o ID --mountpoint "$mount")
evict() { "$rclone" rc --unix-socket "$sock" vfs/evict-file "file=$1"; }
exec 8<"$mount/arquivo teste"
cat <&8 > /dev/null
cat "$mount/outro" > /dev/null
evict 'arquivo teste' | python3 -c 'import json,sys; assert json.load(sys.stdin) == {"busy":True,"removed":False}'
exec 8<&-
evict 'arquivo teste' | python3 -c 'import json,sys; assert json.load(sys.stdin) == {"busy":False,"removed":True}'
test "$(findmnt -n -o ID --mountpoint "$mount")" = "$mounted"
test "$(find "$root/cache/vfs" -type f -name 'arquivo teste' | wc -l)" -eq 0
test "$(find "$root/cache/vfs" -type f -name outro | wc -l)" -eq 1
cmp "$root/remote/arquivo teste" "$mount/arquivo teste"
evict 'arquivo teste' >/dev/null
evict 'arquivo teste' | python3 -c 'import json,sys; assert json.load(sys.stdin) == {"busy":False,"removed":False}'
if evict '../arquivo teste' >/dev/null 2>&1; then exit 1; fi
printf 'aguarda envio\n' > "$mount/novo"
evict novo | python3 -c 'import json,sys; assert json.load(sys.stdin) == {"busy":True,"removed":False}'
for attempt in $(seq 1 30); do
    if test -f "$root/remote/novo" && cmp -s "$root/remote/novo" "$mount/novo"; then
        printf 'FUSE checks passed: selective eviction, continuous mount, subsequent read, and protection for open or pending uploads.\n'
        exit 0
    fi
    sleep 1
done
cat "$log"
exit 1

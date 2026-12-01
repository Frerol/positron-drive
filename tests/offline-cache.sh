#!/usr/bin/env bash
# Offline behaviour of pinned files (patches/vfs-offline.patch). The mount uses
# an SFTP remote served by rclone itself on localhost; stopping that server is
# a real loss of connection: listings, hashes and reads all fail.
set -euo pipefail
rclone=$(realpath "$1")
root=$(mktemp -d)
socket="$root/rc.sock"
mount="$root/mount"
cache="$root/cache"
remote="$root/remote"
config="$root/rclone.conf"
mkdir -p "$mount" "$remote/folder" "$cache"
server=
cleanup() {
    if [[ -n "$server" ]]; then kill "$server" 2>/dev/null || :; fi
    if mountpoint -q "$mount"; then fusermount3 -u "$mount" || return; fi
    rm -rf -- "$root"
}
trap cleanup EXIT

port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
password=$(head -c 24 /dev/urandom | base64)
cat > "$config" <<CONFIG
[server]
type = sftp
host = 127.0.0.1
port = $port
user = test
pass = $("$rclone" obscure "$password")
CONFIG
go_online() {
    # The server must see deletions made directly in its served directory.
    "$rclone" serve sftp "$remote" --config /dev/null --addr "127.0.0.1:$port" --user test \
        --pass "$password" --dir-cache-time 0s --cache-dir "$root/server-cache" --log-file "$root/server.log" &
    server=$!
    for attempt in {1..50}; do
        if python3 -c 'import socket,sys; socket.create_connection(("127.0.0.1", int(sys.argv[1])), 1)' "$port" 2>/dev/null; then
            return
        fi
        sleep .1
    done
    return 1
}
go_offline() { kill "$server"; wait "$server" 2>/dev/null || :; server=; }

# Pinned files are re-checked every 30 minutes by default, to keep API use low.
grep -Eq -- '--vfs-pin-refresh-interval Duration .*\(default 30m0s\)' <<< "$("$rclone" mount --help)" ||
    { printf '%s\n' 'The pin refresh interval does not default to 30 minutes.' >&2; exit 1; }
go_online
"$rclone" mount server: "$mount" --config "$config" --cache-dir "$cache" \
    --daemon --daemon-wait 12s --log-file "$root/mount.log" --vfs-cache-mode full -v \
    --vfs-handle-caching 0s --dir-cache-time 1s --vfs-cache-poll-interval 200ms \
    --vfs-cache-max-age 5s --vfs-pin-refresh-interval 1s \
    --contimeout 1s --timeout 2s --low-level-retries 1 \
    --rc --rc-no-auth --rc-addr "unix://$socket" || { cat "$root/mount.log"; exit 1; }
call() { "$rclone" rc --unix-socket "$socket" "$@"; }
cached="$cache/vfs/server/folder/doc"
pins="$cache/vfsPins/server.json"
is_pinned() { grep -Fq "\"$1\":true" "$pins"; }
fail() { printf '%s\n' "$1" >&2; tail -40 "$root/mount.log" >&2; exit 1; }
wait_for() { # wait_for SECONDS COMMAND...
    local deadline=$((SECONDS + $1))
    shift
    until "$@"; do
        ((SECONDS < deadline)) || return 1
        sleep .2
    done
}

printf 'first version\n' > "$remote/folder/doc"
head -c 40M /dev/urandom > "$remote/folder/big"
call vfs/pin-file file=folder/doc pinned=true >/dev/null
call vfs/pin-file file=folder/big pinned=true >/dev/null

# Offline: listings expire (1 s) and stay unused for longer than rclone's old
# forget period (2 s). The pinned file must stay listed and readable, and
# reading it without a hash from the server must not discard the cached copy.
go_offline
offline_rounds() {
    [[ $(grep -c 'Using the last directory listing' "$root/mount.log") -ge 4 ]]
}
wait_for 15 offline_rounds || fail 'The refresher did not retry the listing four times while offline.'
is_pinned folder/doc && is_pinned folder/big || fail 'An outage dropped a pin.'
test "$(ls "$mount/folder" | tr '\n' ' ')" = 'big doc ' || fail 'The pinned file disappeared from the listing offline.'
test "$(cat "$mount/folder/doc")" = 'first version' || fail 'The pinned file was not readable offline.'
cmp -s "$cached" <(printf 'first version\n') || fail 'Reading offline discarded the cached copy.'
grep -q 'Using the last directory listing' "$root/mount.log" || fail 'The stale listing was not used.'

# Back online, a change made elsewhere is downloaded without anyone opening the file.
printf 'second, longer version\n' > "$remote/folder/doc"
head -c 40M /dev/urandom > "$remote/folder/big"
go_online
wait_for 30 cmp -s "$cached" "$remote/folder/doc" || fail 'The changed pinned file was not downloaded again.'
wait_for 60 cmp -s "$cache/vfs/server/folder/big" "$remote/folder/big" ||
    fail 'The changed large pinned file was not downloaded completely.'
printf '%s\n' 'Pinned files stay listed and readable offline and are downloaded again after a remote change.'

# A deletion on the server returns the cached copy to normal age-based cleanup.
rm -- "$remote/folder/doc"
wait_for 15 grep -Fq 'folder/doc: vfs cache: dropped pin after three confirmed missing rounds' "$root/mount.log" ||
    fail 'The refresher did not remove the pin for the deleted file.'
[[ -f "$pins" ]] && ! is_pinned folder/doc && is_pinned folder/big ||
    fail 'Remote deletion changed the wrong pins.'
wait_for 15 test ! -e "$cached" || fail 'Normal cleanup did not remove the unpinned copy.'
printf '%s\n' 'Pins survive an outage and a remotely deleted file returns to normal cleanup after three confirmations.'

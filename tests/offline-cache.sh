#!/usr/bin/env bash
# Offline behaviour of pinned files (patches/vfs-offline.patch). The mount uses
# an SFTP remote served by rclone itself on localhost; stopping that server is
# a real loss of connection: listings, hashes and reads all fail.
set -euo pipefail
rclone=$(realpath "$1")
root=$(mktemp -d)
export LANG=C XDG_CONFIG_HOME="$root/config"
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
start_mount() {
    "$rclone" mount server: "$mount" --config "$config" --cache-dir "$cache" \
        --daemon --daemon-wait 12s --log-file "$root/mount.log" --vfs-cache-mode full -v \
        --vfs-handle-caching 0s --dir-cache-time 1s --vfs-cache-poll-interval 200ms \
        --vfs-cache-max-age 5s --vfs-pin-refresh-interval "$1" --vfs-write-back 1s \
        --contimeout 1s --timeout 2s --low-level-retries 1 \
        --rc --rc-no-auth --rc-addr "unix://$socket" || { cat "$root/mount.log"; return 1; }
}
go_online
start_mount 1s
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

# A rename the server refuses must not detach the file from its cached copy,
# which is read below without a connection.
chmod a-w "$remote/folder"
if mv -- "$mount/folder/doc" "$mount/folder/renamed" 2>/dev/null; then fail 'A refused rename succeeded.'; fi
chmod u+w "$remote/folder"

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

# Start a fresh mount with the server available for backend initialization.
# Delay pin refresh so the folder receives no live listing in the new mount.
mkdir "$remote/folder/nested"
printf 'kept across restart\n' > "$remote/folder/nested/doc"
call vfs/refresh dir=folder >/dev/null
call vfs/pin-file file=folder/nested/doc pinned=true >/dev/null
fusermount3 -u "$mount"
mount_stopped() { ! call rc/list >/dev/null 2>&1; }
wait_for 10 mount_stopped || fail 'The first mount did not stop.'
if [[ -S "$socket" ]]; then rm -f -- "$socket"; fi
start_mount 1h
go_offline
test "$(ls "$mount/folder/nested")" = doc || fail 'The saved folder was not browsable after restart.'
test "$(cat "$mount/folder/nested/doc")" = 'kept across restart' ||
    fail 'The kept file could not be read from the saved listing.'
grep -Fq 'folder/nested: Using a saved directory listing' "$root/mount.log" ||
    fail 'The restarted mount did not load the saved directory listing.'
printf 'offline edit\n' >> "$mount/folder/nested/doc"
expected="$root/expected"
printf 'kept across restart\noffline edit\n' > "$expected"
cmp -s "$mount/folder/nested/doc" "$expected" || fail 'The offline edit was not readable from the cache.'
test "$(cat "$remote/folder/nested/doc")" = 'kept across restart' ||
    fail 'The server file changed while the server was stopped.'
go_online
wait_for 25 cmp -s "$expected" "$remote/folder/nested/doc" || fail 'The offline edit did not reach the server.'
test "$(ls -A "$remote/folder/nested")" = doc || fail 'The offline edit created a second remote file.'
printf '%s\n' 'Saved listings make kept files browsable after restart and offline edits upload after reconnecting.'

# Starting without a connection (protondrive-keep-session.patch). The real
# Proton Drive backend gets a saved session and a proxy port that refuses
# every connection: the mount starts read-only, keeps the session, never
# tries a password login, and reports "offline" until it connects.
fusermount3 -u "$mount"
wait_for 10 mount_stopped || fail 'The second mount did not stop.'
if [[ -S "$socket" ]]; then rm -f -- "$socket"; fi
closed=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
proton_config="$root/proton.conf"
cat > "$proton_config" <<CONFIG
[positron-drive]
type = protondrive
username = test
password = $("$rclone" obscure placeholder)
client_uid = uid
client_access_token = access
client_refresh_token = refresh
client_salted_key_pass = c2FsdGVk
CONFIG
state="$root/backend-state"
# A saved listing of the root, as an earlier connected mount leaves it
# (vfsDirs/<remote>/<SHA-256 of the remote>/<SHA-256 of the folder>.json).
read -r remote_key _ < <(printf '%s' positron-drive: | sha256sum)
read -r root_key _ < <(printf '' | sha256sum)
mkdir -p "$root/proton-cache/vfsDirs/positron-drive/$remote_key"
printf '{"path":"","entries":[{"n":"%s","d":true,"m":"2026-01-01T00:00:00Z"}]}' "$(printf kept | base64)" \
    > "$root/proton-cache/vfsDirs/positron-drive/$remote_key/$root_key.json"
start_proton() {
    POSITRON_DRIVE_BACKEND_STATE="$state" POSITRON_DRIVE_OFFLINE_START="$1" \
        "$rclone" mount positron-drive: "$mount" --config "$proton_config" --cache-dir "$root/proton-cache" \
        --daemon --daemon-wait 12s --log-file "$root/proton.log" --vfs-cache-mode full -v \
        --http-proxy "http://127.0.0.1:$closed" --contimeout 1s --timeout 2s --low-level-retries 1
}
start_proton '' 2>/dev/null && fail 'Without the offline start, the backend mounted without a connection.'
test "$(cat "$state")" = offline || fail 'A failed start without a connection was not reported as offline.'
start_proton 1 || { cat "$root/proton.log"; fail 'The backend did not start without a connection.'; }
test "$(findmnt -nr -o SOURCE --mountpoint "$mount")" = positron-drive: ||
    fail 'The offline mount source is not exactly positron-drive:.'
test "$(cat "$state")" = offline || fail 'The offline start was not reported as offline.'
test "$(ls "$mount")" = kept || fail 'The offline mount did not show the saved root listing.'
for change in "touch $mount/new" "mkdir $mount/other" "rmdir $mount/kept" "mv $mount/kept $mount/moved"; do
    error=$($change 2>&1) && fail "$change succeeded before connecting."
    [[ "$error" == *'Read-only file system'* ]] || fail "$change failed with \"$error\" instead of a read-only error."
done
grep -Fq "starting read-only and connecting in the background" "$root/proton.log" ||
    fail 'The log does not say the mount started read-only.'
grep -Fxq 'client_refresh_token = refresh' "$proton_config" || fail 'The offline start changed the saved session.'
if grep -Fq 'Using username and password' "$root/proton.log"; then
    fail 'The offline start tried a password login.'
fi
fusermount3 -u "$mount"
printf '%s\n' 'Without a connection the Proton Drive mount starts read-only, keeps the session and reports offline.'

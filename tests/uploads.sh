#!/usr/bin/env bash
# Pending uploads in the controller: the count in status, and unmount refusing
# (exit 5) while files wait to be uploaded unless --force is given.
set -euo pipefail

root=$(mktemp -d)
runtime=
trap 'rm -rf -- "$root" ${runtime:+"$runtime"}' EXIT
# AF_UNIX limits socket paths even when TMPDIR allows longer paths.
runtime=$(mktemp -d /tmp/positron-uploads.XXXXXX)
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
control="$project/app/positron-drive-control"
export HOME="$root/home" XDG_RUNTIME_DIR="$runtime" XDG_CONFIG_HOME="$root/config"
export LANG=C TEST_LOG="$root/actions" UPLOADS_FILE="$root/uploads"
unset LANGUAGE LC_ALL LC_MESSAGES
bin="$HOME/.local/share/positron-drive/bin"
mkdir -p "$root/mock" "$bin" "$HOME/ProtonDrive" "$XDG_RUNTIME_DIR/positron-drive"
python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' \
    "$XDG_RUNTIME_DIR/positron-drive/rc.sock"

cat > "$root/mock/command" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "${0##*/}" in
    findmnt) printf '%s\n' 'positron-drive:' ;;
    systemctl)
        case "$2" in
            is-enabled) exit 1 ;;
            stop) printf '%s\n' stop >> "$TEST_LOG" ;;
        esac
        ;;
    rclone-protondrive)
        [[ "$1 $4" == "rc vfs/stats" ]]
        read -r progress queued < "$UPLOADS_FILE"
        printf '{\n\t"diskCache": {\n\t\t"uploadsInProgress": %s,\n\t\t"uploadsQueued": %s\n\t}\n}\n' "$progress" "$queued"
        ;;
esac
MOCK
chmod 0755 "$root/mock/command"
for name in findmnt systemctl; do ln -s "$root/mock/command" "$root/mock/$name"; done
ln -s "$root/mock/command" "$bin/rclone-protondrive"
export PATH="$root/mock:$PATH"

printf '1 2\n' > "$UPLOADS_FILE"
test "$("$control" status)" = 'mounted disabled 3 none'

: > "$TEST_LOG"
code=0
output=$("$control" unmount 2>"$root/message") || code=$?
test "$code" = 5
test "$output" = 3
grep -q '3 files are still waiting to be uploaded' "$root/message"
test ! -s "$TEST_LOG"

"$control" unmount --force
test "$(cat "$TEST_LOG")" = stop

printf '0 0\n' > "$UPLOADS_FILE"
: > "$TEST_LOG"
"$control" unmount
test "$(cat "$TEST_LOG")" = stop
printf '%s\n' 'Pending uploads are reported and guard unmounting.'

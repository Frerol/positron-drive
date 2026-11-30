#!/usr/bin/env bash
set -euo pipefail

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
export HOME="$root/home"
export XDG_RUNTIME_DIR="$root/runtime"
export TEST_LOG="$root/actions"
export MOUNT_STATE="$root/state"
bin="$HOME/.local/share/positron-drive/bin"
mkdir -p "$root/mock" "$bin"
mock="$root/mock/command"

cat > "$mock" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
command=${0##*/}
state=$(cat "$MOUNT_STATE")
case "$command" in
    findmnt)
        case "$state" in
            stale|live) printf '%s\n' 'positron-drive:' ;;
            foreign) printf '%s\n' 'other:' ;;
            *) exit 1 ;;
        esac
        ;;
    stat)
        if [[ "$state" == stale ]]; then
            printf '%s\n' 'stat: Transport endpoint is not connected' >&2
            exit 1
        fi
        ;;
    fusermount3)
        [[ "$state" == stale ]]
        printf '%s\n' detach >> "$TEST_LOG"
        printf '%s\n' absent > "$MOUNT_STATE"
        ;;
    mkdir)
        [[ "$state" == absent ]]
        printf '%s\n' mkdir >> "$TEST_LOG"
        /usr/bin/mkdir "$@"
        ;;
    rclone-protondrive)
        [[ "$1" == mount && "$2" == positron-drive: && "$3" == "$HOME/ProtonDrive" ]]
        # Proton's pattern: external-drive-{name}@{semver}-{channel}, where the
        # name has only lowercase letters and underscores.
        [[ "${RCLONE_PROTONDRIVE_APP_VERSION:-}" =~ ^external-drive-[a-z_]+@[0-9]+\.[0-9]+\.[0-9]+-stable$ ]]
        [[ "$RCLONE_PROTONDRIVE_APP_VERSION" == external-drive-positron_drive@* ]]
        printf '%s\n' mount >> "$TEST_LOG"
        ;;
esac
EOF
chmod 0755 "$mock"
for command in findmnt stat fusermount3 mkdir; do
    ln -s "$mock" "$root/mock/$command"
done
ln -s "$mock" "$bin/rclone-protondrive"
export PATH="$root/mock:$PATH"
printf '%s\n' '[positron-drive]' 'type = protondrive' 'client_uid = u' 'client_access_token = a' \
    'client_refresh_token = r' 'client_salted_key_pass = s' > "$HOME/.local/share/positron-drive/rclone.conf"
control="$project/app/positron-drive-control"

printf '%s\n' stale > "$MOUNT_STATE"
"$control" serve
test "$(cat "$TEST_LOG")" = "$(printf '%s\n' detach mkdir mount)"
for state in foreign live; do
    : > "$TEST_LOG"
    printf '%s\n' "$state" > "$MOUNT_STATE"
    if "$control" serve > /dev/null 2>&1; then
        printf 'Unexpected success for a %s mount.\n' "$state" >&2
        exit 1
    fi
    test ! -s "$TEST_LOG"
done
printf '%s\n' 'Mount recovery, protection of existing mounts and the app version sent to Proton verified.'

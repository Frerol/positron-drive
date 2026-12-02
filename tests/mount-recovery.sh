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
        # A backend option set outside rclone.conf (environment or flag) would
        # make rclone rename the mount "positron-drive{hash}:".
        [[ -z "${RCLONE_PROTONDRIVE_APP_VERSION:-}" && "$*" != *--protondrive-* ]]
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
# The app version is written to the remote in rclone.conf, once, in Proton's
# pattern external-drive-{name}@{semver}-{channel} (name: lowercase letters and
# underscores), leaving other lines and remotes as they were.
config="$HOME/.local/share/positron-drive/rclone.conf"
printf '%s\n' '[positron-drive]' 'type = protondrive' 'app_version = old' 'replace_existing_draft = false' 'client_uid = u' \
    'client_access_token = a' 'client_refresh_token = r' 'client_salted_key_pass = s' '' \
    '[other]' 'type = local' 'app_version = keep' 'replace_existing_draft = keep' > "$config"
printf '%s\n' absent > "$MOUNT_STATE"
"$control" serve
"$control" serve
lines=$(awk '/^\[/ { s = $0 } s == "[positron-drive]" && /^app_version/' "$config")
channel=$(sed -n 's/^channel=//p' "$control")
[[ "$channel" == stable || "$channel" == beta || "$channel" == alpha ]] ||
    { printf 'Unknown release channel "%s".\n' "$channel" >&2; exit 1; }
[[ "$lines" =~ ^app_version\ =\ external-drive-[a-z_]+@[0-9]+\.[0-9]+\.[0-9]+-(stable|beta|alpha)$ &&
   "$lines" == *"-$channel" &&
   "$lines" == 'app_version = external-drive-positron_drive@'* ]] ||
    { printf 'Unexpected app_version lines: %s\n' "$lines" >&2; exit 1; }
# A draft left by a failed upload is replaced instead of blocking the file.
drafts=$(awk '/^\[/ { s = $0 } s == "[positron-drive]" && /^replace_existing_draft/' "$config")
[[ "$drafts" == 'replace_existing_draft = true' ]] ||
    { printf 'Unexpected replace_existing_draft lines: %s\n' "$drafts" >&2; exit 1; }
grep -Fxq 'app_version = keep' "$config" && grep -Fxq 'replace_existing_draft = keep' "$config" &&
    grep -Fxq 'client_refresh_token = r' "$config" ||
    { printf '%s\n' 'Other settings changed.' >&2; exit 1; }
printf '%s\n' 'Mount recovery, protection of existing mounts, the app version sent to Proton and draft replacement verified.'

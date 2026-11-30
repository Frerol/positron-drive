#!/usr/bin/env bash
# Service problems in the controller's status (none, offline, signin, failed),
# and signing in while the mount keeps failing: stop, sign in, start again.
set -euo pipefail

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
control="$project/app/positron-drive-control"
export HOME="$root/home" XDG_RUNTIME_DIR="$root/runtime" XDG_CONFIG_HOME="$root/config"
export LANG=C TEST_LOG="$root/actions" SERVICE_STATE="$root/state" SERVICE_LOG="$root/journal"
unset LANGUAGE LC_ALL LC_MESSAGES
bin="$HOME/.local/share/positron-drive/bin"
mkdir -p "$root/mock" "$bin" "$HOME/ProtonDrive"

cat > "$root/mock/command" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
command=${0##*/}
case "$command" in
    findmnt) exit 1 ;;
    systemctl)
        read -r active sub < "$SERVICE_STATE"
        case "$2" in
            show)
                if [[ " $* " == *" -p SubState "* ]]; then
                    printf 'ActiveState=%s\nSubState=%s\n' "$active" "$sub"
                else
                    printf '%s\n' "$active"
                fi
                ;;
            is-enabled) exit 1 ;;
            *) printf '%s\n' "${*:2}" >> "$TEST_LOG" ;;
        esac
        ;;
    journalctl) cat "$SERVICE_LOG" ;;
    secret-tool) ;;
    proton-drive|protondrive) printf '%s\n' "$command $*" | cut -d' ' -f1-2 >> "$TEST_LOG" ;;
esac
MOCK
chmod 0755 "$root/mock/command"
for name in findmnt systemctl journalctl secret-tool; do ln -s "$root/mock/command" "$root/mock/$name"; done
for name in proton-drive protondrive; do ln -s "$root/mock/command" "$bin/$name"; done
export PATH="$root/mock:$PATH"

expect_problem() { # expect_problem PROBLEM ACTIVE SUB LOG
    printf '%s %s\n' "$2" "$3" > "$SERVICE_STATE"
    printf '%s\n' "$4" > "$SERVICE_LOG"
    local got
    got=$("$control" status)
    if [[ "$got" != "unmounted disabled 0 $1" ]]; then
        printf 'Expected problem %s for %s/%s, got "%s".\n' "$1" "$2" "$3" "$got" >&2
        exit 1
    fi
}
init="Fatal error: couldn't initialize a new proton drive instance:"
expect_problem none inactive dead "$init dial tcp: lookup mail.proton.me: no such host"
expect_problem none active running ''
expect_problem offline activating auto-restart "$init Get \"https://mail.proton.me/api\": dial tcp: lookup mail.proton.me: no such host"
expect_problem signin activating auto-restart "$init 422 Unprocessable Entity: Incorrect login credentials"
expect_problem signin failed failed "$init invalid refresh token"
expect_problem failed failed failed 'The mount folder is already in use.'

# Signing in while the mount keeps failing stops it, signs in and starts it again.
printf '%s\n' 'activating auto-restart' > "$SERVICE_STATE"
"$control" login
test "$(cat "$TEST_LOG")" = "$(printf '%s\n' 'stop positron-drive.service' \
    'reset-failed positron-drive.service' 'proton-drive auth' \
    'protondrive --rclone-bin' 'start positron-drive.service')"

# A stopped drive is not started by signing in; a running one refuses.
: > "$TEST_LOG"
printf '%s\n' 'inactive dead' > "$SERVICE_STATE"
"$control" login
test "$(cat "$TEST_LOG")" = "$(printf '%s\n' 'proton-drive auth' 'protondrive --rclone-bin')"
printf '%s\n' 'active running' > "$SERVICE_STATE"
if "$control" login 2>/dev/null; then exit 1; fi
# Stopping the unit ends rclone with SIGTERM (exit 143). The unit must count
# that as success, or every unmount leaves it "failed" and shows an error.
unit="$project/app/positron-drive.service"
awk '/^\[/ { section = $0 } section == "[Service]" && /^SuccessExitStatus=/ { print }' "$unit" |
    grep -Eq '(=|[[:space:]])143([[:space:]]|$)' ||
    { printf '%s\n' 'The unit does not treat exit 143 (stopped by SIGTERM) as success.' >&2; exit 1; }
printf '%s\n' 'Service problems are classified, signing in recovers a failing mount, and a stopped unit is not failed.'

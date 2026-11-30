#!/usr/bin/env bash
# The controller's migrate command: moving an installation made under the old
# name (v0.3.0 and earlier) to Positron Drive, restoring the unit's state, and
# refusing when the old drive is still mounted or both installations exist.
set -euo pipefail

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
control="$project/app/positron-drive-control"
export LANG=C TEST_LOG="$root/actions" MOCK_STATE="$root/state"
unset LANGUAGE LC_ALL LC_MESSAGES

cat > "$root/command" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
command=${0##*/}
read -r enabled active source stale < "$MOCK_STATE"
case "$command" in
    findmnt) [[ "$source" == - ]] || printf '%s\n' "$source" ;;
    stat)
        if [[ "$stale" == stale ]]; then
            printf '%s\n' "stat: cannot statx '$2': Transport endpoint is not connected" >&2
            exit 1
        fi
        ;;
    systemctl)
        case "$2" in
            is-enabled) [[ "$enabled" == enabled ]] ;;
            show) printf '%s\n' "$active" ;;
            *) printf '%s\n' "${*:2}" >> "$TEST_LOG" ;;
        esac
        ;;
    fusermount3) printf '%s\n' "$command $*" >> "$TEST_LOG" ;;
esac
MOCK
chmod 0755 "$root/command"

fail() { printf '%s\n' "$*" >&2; exit 1; }

# setup ENABLED ACTIVE MOUNT_SOURCE [stale]: a fresh home with an old installation.
setup() {
    rm -rf -- "$root/home" "$root/config" "$root/mock"
    export HOME="$root/home" XDG_CONFIG_HOME="$root/config" XDG_RUNTIME_DIR="$root/runtime"
    mkdir -p "$root/mock"
    for name in findmnt stat systemctl fusermount3; do ln -s "$root/command" "$root/mock/$name"; done
    export PATH="$root/mock:$PATH"
    printf '%s %s %s %s\n' "$1" "$2" "$3" "${4:-live}" > "$MOCK_STATE"
    : > "$TEST_LOG"
    # AppRun runs the controller from the AppImage, which sets APPIMAGE.
    export APPIMAGE="$root/Positron Drive.AppImage"
    : > "$APPIMAGE"
    autostart="$XDG_CONFIG_HOME/autostart/positron-drive.desktop"
    old="$HOME/.local/share/protondrive-suite"
    new="$HOME/.local/share/positron-drive"
    units="$XDG_CONFIG_HOME/systemd/user"
    mkdir -p "$old/bin" "$old/cache/vfs/protondrive-suite/Docs" "$old/cache/vfsMeta/protondrive-suite/Docs" \
        "$old/cache/vfsPins" "$XDG_CONFIG_HOME/protondrive-suite" "$units" "$HOME/ProtonDrive"
    printf '%s\n' '[other]' 'type = local' '' '[protondrive-suite]' 'type = protondrive' 'note = [protondrive-suite]' \
        > "$old/rclone.conf"
    printf '%s\n' data > "$old/cache/vfs/protondrive-suite/Docs/a.txt"
    printf '%s\n' '{}' > "$old/cache/vfsMeta/protondrive-suite/Docs/a.txt"
    printf '%s\n' '{"Docs/a.txt":true}' > "$old/cache/vfsPins/protondrive-suite.json"
    for name in protondrive-suite-control rclone-protondrive proton-drive protondrive; do : > "$old/bin/$name"; done
    printf '%s\n' pt_BR > "$XDG_CONFIG_HOME/protondrive-suite/language"
    : > "$units/protondrive-suite.service"
}

# An enabled, running installation: everything moves; once AppRun has
# installed the new unit, the drive mounts again and, as the old unit started
# at login, the app now opens at login (autostart entry).
setup enabled active -
"$control" migrate
[[ ! -e "$old" && -d "$new" ]] || fail 'The data directory was not moved.'
test "$(cat "$new/rclone.conf")" = "$(printf '%s\n' '[other]' 'type = local' '' '[positron-drive]' \
    'type = protondrive' 'note = [protondrive-suite]')" || fail 'The remote was not renamed in rclone.conf.'
test "$(cat "$new/cache/vfs/positron-drive/Docs/a.txt")" = data || fail 'The vfs cache was not renamed.'
test -f "$new/cache/vfsMeta/positron-drive/Docs/a.txt" || fail 'The vfsMeta cache was not renamed.'
test "$(cat "$new/cache/vfsPins/positron-drive.json")" = '{"Docs/a.txt":true}' || fail 'The pin file was not renamed.'
[[ ! -e "$new/cache/vfs/protondrive-suite" && ! -e "$new/cache/vfsPins/protondrive-suite.json" ]] ||
    fail 'Cache entries under the old name are left.'
test "$(cat "$XDG_CONFIG_HOME/positron-drive/language")" = pt_BR || fail 'The language setting was not moved.'
[[ ! -e "$XDG_CONFIG_HOME/protondrive-suite" ]] || fail 'The old config directory is left.'
[[ ! -e "$units/protondrive-suite.service" ]] || fail 'The old unit file is left.'
[[ ! -e "$new/bin/protondrive-suite-control" && -e "$new/bin/rclone-protondrive" ]] ||
    fail 'The old controller is left or other binaries were removed.'
test "$(cat "$TEST_LOG")" = "$(printf '%s\n' 'stop protondrive-suite.service' \
    'disable protondrive-suite.service' 'reset-failed protondrive-suite.service')" ||
    fail "Unexpected unit actions: $(cat "$TEST_LOG")"
test "$(cat "$new/migration")" = 'enabled active' || fail 'The old unit state was not kept.'
: > "$TEST_LOG"
: > "$units/positron-drive.service"
"$control" migrate
test "$(cat "$TEST_LOG")" = "$(printf '%s\n' daemon-reload 'start positron-drive.service')" ||
    fail "Unexpected restore actions: $(cat "$TEST_LOG")"
grep -Fxq "Exec=\"$APPIMAGE\" --autostart" "$autostart" || fail 'Opening at login was not kept.'
[[ ! -e "$new/migration" ]] || fail 'The migration marker is left.'
: > "$TEST_LOG"
"$control" migrate
[[ ! -s "$TEST_LOG" ]] || fail 'A finished migration ran again.'

# A disabled, stopped installation stays disabled and stopped.
setup disabled inactive -
: > "$units/positron-drive.service"
"$control" migrate
test "$(cat "$TEST_LOG")" = "$(printf '%s\n' 'stop protondrive-suite.service' \
    'disable protondrive-suite.service' 'reset-failed protondrive-suite.service' daemon-reload)" ||
    fail "A disabled unit was changed: $(cat "$TEST_LOG")"
[[ ! -e "$autostart" ]] || fail 'A disabled installation now opens at login.'

# An interrupted migration keeps the state recorded before the old unit stopped.
setup disabled inactive -
printf '%s\n' 'enabled active' > "$old/migration"
: > "$units/positron-drive.service"
"$control" migrate
[[ -f "$autostart" ]] && grep -Fxq 'start positron-drive.service' "$TEST_LOG" ||
    fail 'The recorded state was lost after an interruption.'

# A stale old mount is detached; a live one stops the migration.
setup enabled active protondrive-suite: stale
"$control" migrate
grep -Fxq "fusermount3 -u $HOME/ProtonDrive" "$TEST_LOG" || fail 'A stale old mount was not detached.'
setup enabled active protondrive-suite:
if "$control" migrate 2>/dev/null; then fail 'Migrated while the old drive was mounted.'; fi
[[ -d "$old" && ! -e "$new" ]] || fail 'Data moved while the old drive was mounted.'

# Two installations: nothing is touched.
setup enabled active -
mkdir -p "$new"
if "$control" migrate 2>/dev/null; then fail 'Migrated over an existing installation.'; fi
[[ -d "$old/cache" && ! -s "$TEST_LOG" ]] || fail 'Changed something with two installations.'

# Nothing to migrate: nothing happens.
setup enabled active -
rm -rf -- "$old"
"$control" migrate
[[ ! -s "$TEST_LOG" && ! -e "$new" ]] || fail 'Acted without an old installation.'
printf '%s\n' 'An installation under the old name is migrated and its unit state restored.'

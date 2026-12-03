#!/usr/bin/env bash
# The drive is mounted only while the app is open (mocked): the unit is bound
# to the app's scope, mount refuses without it, "Open at login" is an XDG
# autostart entry, and a unit enabled by an earlier build becomes that entry.
set -euo pipefail

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
control="$project/app/positron-drive-control"
unit="$project/app/positron-drive.service"
export HOME="$root/home" XDG_RUNTIME_DIR="$root/runtime" XDG_CONFIG_HOME="$root/config"
export LANG=C TEST_LOG="$root/actions" SCOPE_STATE="$root/scope"
unset LANGUAGE LC_ALL LC_MESSAGES APPIMAGE
bin="$HOME/.local/share/positron-drive/bin"
mkdir -p "$root/mock" "$bin"
autostart="$XDG_CONFIG_HOME/autostart/positron-drive.desktop"
fail() { printf '%s\n' "$*" >&2; exit 1; }

cat > "$root/mock/command" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "${0##*/}" in
    findmnt) exit 1 ;;
    systemctl)
        case "$2" in
            is-active) [[ "${*: -1}" == positron-drive-app.scope && -f "$SCOPE_STATE" ]] ;;
            show) printf '%s\n' 'ActiveState=inactive' 'SubState=dead' ;;
            *) printf '%s\n' "${*:2}" >> "$TEST_LOG" ;;
        esac
        ;;
    rclone-protondrive) [[ "$1" == listremotes ]] && printf '%s\n' 'positron-drive:' ;;
esac
MOCK
chmod 0755 "$root/mock/command"
for name in findmnt systemctl; do ln -s "$root/mock/command" "$root/mock/$name"; done
ln -s "$root/mock/command" "$bin/rclone-protondrive"
export PATH="$root/mock:$PATH"

# The unit is bound to the app's scope and has no [Install] section, so
# nothing but the app can start it.
grep -Fxq 'BindsTo=positron-drive-app.scope' "$unit" && grep -Fxq 'After=positron-drive-app.scope' "$unit" ||
    fail 'The mount unit is not bound to the app scope.'
if grep -Fxq '[Install]' "$unit"; then fail 'The mount unit can still be enabled.'; fi
# Whenever the unit stops, the Dolphin Places entry is hidden, ignoring errors.
grep -Fxq 'ExecStopPost=-"%h/.local/share/positron-drive/bin/positron-drive-control" dolphin-place hide' "$unit" ||
    fail 'The unit does not hide the Places entry when it stops.'

# Without the app (no scope), mount refuses and does not start the unit.
: > "$TEST_LOG"
code=0
message=$("$control" mount 2>&1) || code=$?
[[ "$code" == 7 ]] || fail "Expected exit 7 without the app scope, got $code."
[[ "$message" == *'Open Positron Drive to mount the drive'* ]] || fail "Unexpected message: $message"
[[ ! -s "$TEST_LOG" ]] || fail "Acted without the app: $(cat "$TEST_LOG")"
touch "$SCOPE_STATE"
"$control" mount >/dev/null 2>&1 || :
grep -Fxq 'start positron-drive.service' "$TEST_LOG" || fail 'Did not start the unit with the app open.'

# Open at login: an autostart entry that runs the AppImage with --autostart.
test "$("$control" status)" = 'unmounted disabled 0 none' || fail 'Opening at login is on by default.'
if "$control" auto-on 2>/dev/null; then fail 'Turned on without knowing the AppImage.'; fi
[[ ! -e "$autostart" ]] || fail 'Wrote an autostart entry without the AppImage.'
mkdir -p "$root/apps/a \$b\"c"
export APPIMAGE="$root/apps/a \$b\"c/Positron.AppImage"
: > "$APPIMAGE"
"$control" auto-on
grep -Fxq "Exec=\"$root/apps/a \\\\\$b\\\\\"c/Positron.AppImage\" --autostart" "$autostart" ||
    fail "Exec is not quoted as the desktop entry rules ask: $(grep Exec "$autostart")"
if command -v desktop-file-validate >/dev/null; then desktop-file-validate "$autostart"; fi
test "$("$control" status)" = 'unmounted enabled 0 none' || fail 'status does not report opening at login.'
# An updater moving the AppImage: the next start points the entry at the new path.
mkdir -p "$root/apps/new place"
moved="$root/apps/new place/Positron.AppImage"
: > "$moved"
APPIMAGE="$moved" "$control" autostart-sync
grep -Fxq "Exec=\"$moved\" --autostart" "$autostart" || fail "The entry still points at the old file: $(grep Exec "$autostart")"
before=$(stat -c %Y.%i "$autostart")
APPIMAGE="$moved" "$control" autostart-sync
test "$before" = "$(stat -c %Y.%i "$autostart")" || fail 'Rewrote an entry that was already right.'
"$control" auto-off
[[ ! -e "$autostart" ]] || fail 'auto-off kept the autostart entry.'
APPIMAGE="$moved" "$control" autostart-sync
[[ ! -e "$autostart" ]] || fail 'autostart-sync turned opening at login on.'
test "$("$control" status)" = 'unmounted disabled 0 none' || fail 'status still reports opening at login.'

# A mount unit enabled by an earlier build (graphical-session.target wants it)
# is disabled, and the app opens at login instead.
wants="$XDG_CONFIG_HOME/systemd/user/graphical-session.target.wants"
mkdir -p "$wants"
ln -s ../positron-drive.service "$wants/positron-drive.service"
: > "$TEST_LOG"
"$control" migrate
[[ ! -e "$wants/positron-drive.service" && ! -L "$wants/positron-drive.service" ]] ||
    fail 'The enabled unit was not disabled.'
grep -Fxq 'disable positron-drive.service' "$TEST_LOG" || fail "Unexpected actions: $(cat "$TEST_LOG")"
[[ -f "$autostart" ]] || fail 'Mounting at login was not turned into opening at login.'
: > "$TEST_LOG"
"$control" migrate
[[ ! -s "$TEST_LOG" ]] || fail 'Converted the unit twice.'
printf '%s\n' 'The mount is bound to the app, needs it to start, and opening at login uses an autostart entry.'

#!/usr/bin/env bash
# The Dolphin integration in the controller (mocked): its state, installing it
# from the AppImage with the environment.d file, removing it, cleaning up what
# scripts/install-dolphin.sh used to install, and pin/unpin for the action.
set -euo pipefail

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
control="$project/app/positron-drive-control"
export HOME="$root/home" XDG_RUNTIME_DIR="$root/runtime" XDG_CONFIG_HOME="$root/config"
export LANG=C TEST_LOG="$root/actions" PIN_ANSWER="$root/pin-answer"
unset LANGUAGE LC_ALL LC_MESSAGES APPDIR XDG_DATA_HOME
data="$HOME/.local/share/positron-drive"
bin="$data/bin"
mkdir -p "$root/mock" "$bin" "$HOME/ProtonDrive/Docs"
fail() { printf '%s\n' "$*" >&2; exit 1; }

cat > "$root/mock/command" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "${0##*/}" in
    dolphin) ;;
    kbuildsycoca6) printf '%s\n' kbuildsycoca6 >> "$TEST_LOG" ;;
    notify-send) printf 'notify %s\n' "${*: -1}" >> "$TEST_LOG" ;;
    rclone-protondrive)
        printf 'rc %s\n' "${*: -3}" >> "$TEST_LOG"
        if [[ " $* " == *" vfs/evict-file "* ]]; then
            file=${*: -2:1}
            file=${file#file=}
            if [[ "$file" == "${RELEASE_FAIL_FILE:-}" ]]; then
                printf 'Failed to rc: connection refused\n' >&2
                exit 1
            elif [[ "$file" == "${RELEASE_BUSY_FILE:-}" ]]; then
                printf '{"removed": false, "busy": true, "unpinned": false}\n'
            elif [[ "$file" == "${RELEASE_EMPTY_FILE:-}" ]]; then
                printf '{"removed": false, "busy": false, "unpinned": true}\n'
            else
                printf '{"removed": true, "busy": false, "unpinned": true}\n'
            fi
            exit 0
        fi
        answer=$(cat "$PIN_ANSWER")
        if [[ "${*: -2:1}" == "file=${PIN_LIMIT_FILE:-}" ]]; then answer=limit; fi
        if [[ "$answer" == limit ]]; then
            printf '%s\n' 'Failed to rc: pinned files would exceed the cache size limit' >&2
            exit 1
        fi
        printf '{"pinned": %s}\n' "$answer"
        ;;
esac
MOCK
chmod 0755 "$root/mock/command"
for name in dolphin kbuildsycoca6 notify-send; do ln -s "$root/mock/command" "$root/mock/$name"; done
ln -s "$root/mock/command" "$bin/rclone-protondrive"
export PATH="$root/mock:$PATH"

env_file="$XDG_CONFIG_HOME/environment.d/positron-drive.conf"
plugins="$data/dolphin/plugins/kf6"
# A fake AppImage with the layout scripts/build-dolphin-plugins.sh produces.
appdir="$root/appdir"
source="$appdir/usr/lib/positron-drive/dolphin"
mkdir -p "$source/plugins/kf6/overlayicon" "$source/plugins/kf6/kfileitemaction"
printf 'overlay v1' > "$source/plugins/kf6/overlayicon/positron-drive-overlay.so"
printf 'actions v1' > "$source/plugins/kf6/kfileitemaction/positron-drive-offline-actions.so"
for badge in kept temporary partial drive-{mounted,unmounted,offline,error}-{light,dark}; do printf '<svg/>' > "$source/$badge.svg"; done

# On by default when Dolphin is installed. Without the AppImage it cannot install.
test "$("$control" dolphin)" = on || fail 'The integration is not on by default.'
if "$control" dolphin-sync 2>/dev/null; then fail 'Installed without the AppImage.'; fi

# Installing copies the plugins and badges and writes the environment.d file,
# saying once that a new session is needed.
message=$(APPDIR="$appdir" "$control" dolphin-sync)
[[ "$message" == *'Log out and back in once'* ]] || fail "No relogin notice: $message"
test "$(cat "$plugins/overlayicon/positron-drive-overlay.so")" = 'overlay v1' || fail 'The overlay plugin was not installed.'
test -f "$plugins/kfileitemaction/positron-drive-offline-actions.so" || fail 'The action plugin was not installed.'
for badge in kept temporary partial drive-{mounted,unmounted,offline,error}-{light,dark}; do test -f "$data/dolphin/$badge.svg" || fail "The $badge badge was not installed."; done
grep -Fxq "QT_PLUGIN_PATH=$data/dolphin/plugins\${QT_PLUGIN_PATH:+:\$QT_PLUGIN_PATH}" "$env_file" ||
    fail "Unexpected environment.d file: $(cat "$env_file")"
test -z "$(APPDIR="$appdir" "$control" dolphin-sync)" || fail 'Repeated the relogin notice.'
printf 'overlay v2' > "$source/plugins/kf6/overlayicon/positron-drive-overlay.so"
APPDIR="$appdir" "$control" dolphin-sync >/dev/null
test "$(cat "$plugins/overlayicon/positron-drive-overlay.so")" = 'overlay v2' || fail 'A newer plugin was not installed.'
[[ -z $(find "$data/dolphin" -name '*.new') ]] || fail 'A temporary file is left.'
# A file the AppImage no longer ships (an old badge name) is removed.
: > "$data/dolphin/complete.svg"
APPDIR="$appdir" "$control" dolphin-sync >/dev/null
[[ ! -e "$data/dolphin/complete.svg" && -f "$data/dolphin/partial.svg" ]] || fail 'Stale files were not removed, or current ones were.'

# Turning it off removes everything and stays off.
APPDIR="$appdir" "$control" set-dolphin off >/dev/null
test "$("$control" dolphin)" = off || fail 'The choice was not saved.'
[[ ! -e "$data/dolphin" && ! -e "$env_file" ]] || fail 'Turning it off left files behind.'
APPDIR="$appdir" "$control" dolphin-sync >/dev/null
[[ ! -e "$data/dolphin" ]] || fail 'Installed while turned off.'
APPDIR="$appdir" "$control" set-dolphin on >/dev/null
test "$("$control" dolphin)" = on && test -f "$env_file" || fail 'Turning it on again did not install.'
status=0
"$control" set-dolphin maybe 2>/dev/null || status=$?
test "$status" = 2 || fail "An invalid choice exited $status instead of 2."

# What scripts/install-dolphin.sh installed is removed only when it is ours.
applications="$HOME/.local/share/applications"
mkdir -p "$HOME/.local/bin" "$applications" "$HOME/.local/share/positron-drive-dolphin/plugins"
launcher="$HOME/.local/bin/dolphin-positron-drive"
printf '%s\n' '#!/bin/sh' 'plugin_dir="$HOME/.local/share/positron-drive-dolphin/plugins"' > "$launcher"
printf '%s\n' '[Desktop Entry]' "Exec=$launcher %u" > "$applications/org.kde.dolphin.desktop"
printf '%s\n' '#!/usr/bin/python3' '"""Send a pin or unpin request for one file in the Proton Drive mount."""' \
    > "$HOME/.local/bin/positron-drive-pin"
: > "$TEST_LOG"
APPDIR="$appdir" "$control" dolphin-sync >/dev/null
[[ ! -e "$launcher" && ! -e "$applications/org.kde.dolphin.desktop" && ! -e "$HOME/.local/bin/positron-drive-pin" &&
   ! -e "$HOME/.local/share/positron-drive-dolphin" ]] || fail 'The old installation was not removed.'
grep -Fxq kbuildsycoca6 "$TEST_LOG" || fail 'The menu cache was not refreshed.'
printf '%s\n' '[Desktop Entry]' 'Exec=/opt/my-dolphin %u' > "$applications/org.kde.dolphin.desktop"
printf '%s\n' '#!/bin/sh' 'exec my-own-thing' > "$launcher"
APPDIR="$appdir" "$control" dolphin-sync >/dev/null
[[ -f "$applications/org.kde.dolphin.desktop" && -f "$launcher" ]] || fail "Removed the user's own files."

# pin/unpin: the Dolphin action. --notify also shows the messages as notifications.
: > "$HOME/ProtonDrive/Docs/a.txt"
printf '%s\n' true > "$PIN_ANSWER"
: > "$TEST_LOG"
"$control" pin --notify "$HOME/ProtonDrive/Docs/a.txt" >/dev/null
grep -Fxq 'rc fs=positron-drive: file=Docs/a.txt pinned=true' "$TEST_LOG" || fail "Unexpected rc call: $(cat "$TEST_LOG")"
grep -Fxq 'notify The file is fully cached and protected from cache cleanup.' "$TEST_LOG" ||
    fail "No success notification: $(cat "$TEST_LOG")"
printf '%s\n' false > "$PIN_ANSWER"
: > "$TEST_LOG"
message=$("$control" unpin "$HOME/ProtonDrive/Docs/a.txt")
[[ "$message" == 'The file follows the normal cache cleanup rules again.' ]] || fail "Unexpected message: $message"
grep -q '^notify' "$TEST_LOG" && fail 'Notified without --notify.'
printf '%s\n' limit > "$PIN_ANSWER"
status=0
message=$("$control" pin "$HOME/ProtonDrive/Docs/a.txt" 2>&1) || status=$?
[[ "$status" == 4 && "$message" == *'more space than the cache limit'* ]] || fail "Limit: exit $status, $message"
printf '%s\n' false > "$PIN_ANSWER"
if "$control" pin "$HOME/ProtonDrive/Docs/a.txt" >/dev/null 2>&1; then fail 'Reported a pin that rclone refused.'; fi
: > "$root/outside.txt"
: > "$TEST_LOG"
if "$control" pin --notify "$root/outside.txt" 2>/dev/null; then fail 'Pinned a file outside the drive.'; fi
grep -Fxq 'notify Select a file inside ~/ProtonDrive.' "$TEST_LOG" && ! grep -q '^rc' "$TEST_LOG" ||
    fail "Unexpected actions for a file outside the drive: $(cat "$TEST_LOG")"

# A selection is processed in order and gets one summary notification. Pinning also announces the start.
files=("$HOME/ProtonDrive/Docs/a.txt" "$HOME/ProtonDrive/Docs/b space.txt" "$HOME/ProtonDrive/c.txt")
touch -- "${files[@]:1}"
printf '%s\n' true > "$PIN_ANSWER"
: > "$TEST_LOG"
"$control" pin --notify "${files[@]}" >/dev/null
expected=$(cat <<'LOG'
notify Downloading 3 files to keep them in the cache…
rc fs=positron-drive: file=Docs/a.txt pinned=true
rc fs=positron-drive: file=Docs/b space.txt pinned=true
rc fs=positron-drive: file=c.txt pinned=true
notify 3 files are fully cached and protected from cache cleanup.
LOG
)
[[ $(cat "$TEST_LOG") == "$expected" ]] || fail "Unexpected actions for multi-file pin: $(cat "$TEST_LOG")"

printf '%s\n' false > "$PIN_ANSWER"
: > "$TEST_LOG"
"$control" unpin --notify "${files[@]}" >/dev/null
expected=$(cat <<'LOG'
rc fs=positron-drive: file=Docs/a.txt pinned=false
rc fs=positron-drive: file=Docs/b space.txt pinned=false
rc fs=positron-drive: file=c.txt pinned=false
notify 3 files follow the normal cache cleanup rules again.
LOG
)
[[ $(cat "$TEST_LOG") == "$expected" ]] || fail "Unexpected actions for multi-file unpin: $(cat "$TEST_LOG")"

# If the second file would exceed the limit, leave the first pinned and stop.
printf '%s\n' true > "$PIN_ANSWER"
: > "$TEST_LOG"
status=0
message=$(PIN_LIMIT_FILE='Docs/b space.txt' "$control" pin --notify "${files[@]}" 2>&1 >/dev/null) || status=$?
[[ "$status" == 4 && "$message" == 'Files processed: 1 of 3.'$'\n'* &&
   "$message" == *'more space than the cache limit'* ]] || fail "Partial pin: exit $status, $message"
expected=$(cat <<'LOG'
notify Downloading 3 files to keep them in the cache…
rc fs=positron-drive: file=Docs/a.txt pinned=true
rc fs=positron-drive: file=Docs/b space.txt pinned=true
LOG
)
[[ $(cat "$TEST_LOG") == "$expected"$'\n'"notify $message" ]] ||
    fail "Unexpected actions for partial pin: $(cat "$TEST_LOG")"

# release: frees each file's cached copy and drops its pin too. A busy file is
# counted and the others are still freed; the summary names both counts.
: > "$TEST_LOG"
status=0
message=$(RELEASE_BUSY_FILE='Docs/a.txt' "$control" release --notify "$HOME/ProtonDrive/Docs/a.txt" 2>&1 >/dev/null) || status=$?
[[ "$status" == 3 && "$message" == 'The file is open or pending upload. Close it or wait, then try again.' ]] ||
    fail "Busy release: exit $status, $message"
expected=$(cat <<'LOG'
rc fs=positron-drive: file=Docs/a.txt unpin=true
notify The file is open or pending upload. Close it or wait, then try again.
LOG
)
[[ $(cat "$TEST_LOG") == "$expected" ]] || fail "Unexpected actions for a busy release: $(cat "$TEST_LOG")"

: > "$TEST_LOG"
message=$(RELEASE_EMPTY_FILE='Docs/a.txt' "$control" release "$HOME/ProtonDrive/Docs/a.txt")
[[ "$message" == 'The file already has no cached content.' ]] || fail "Unexpected empty release: $message"
grep -q '^notify' "$TEST_LOG" && fail 'Notified without --notify.'
message=$("$control" release "$HOME/ProtonDrive/Docs/a.txt")
[[ "$message" == 'Cached content removed.' ]] || fail "Unexpected release: $message"

: > "$TEST_LOG"
status=0
message=$(RELEASE_BUSY_FILE='Docs/b space.txt' RELEASE_EMPTY_FILE='c.txt' \
    "$control" release --notify "${files[@]}" 2>&1 >/dev/null) || status=$?
[[ "$status" == 3 && "$message" == '2 files freed from the cache; 1 is open or waiting to be uploaded. Try again later.' ]] ||
    fail "Mixed release: exit $status, $message"
expected=$(cat <<'LOG'
rc fs=positron-drive: file=Docs/a.txt unpin=true
rc fs=positron-drive: file=Docs/b space.txt unpin=true
rc fs=positron-drive: file=c.txt unpin=true
notify 2 files freed from the cache; 1 is open or waiting to be uploaded. Try again later.
LOG
)
[[ $(cat "$TEST_LOG") == "$expected" ]] || fail "Unexpected actions for a mixed release: $(cat "$TEST_LOG")"

: > "$TEST_LOG"
message=$(RELEASE_BUSY_FILE= RELEASE_EMPTY_FILE= "$control" release --notify "${files[@]}")
[[ "$message" == '3 files freed from the cache.' ]] || fail "Unexpected full release: $message"
expected=$(cat <<'LOG'
rc fs=positron-drive: file=Docs/a.txt unpin=true
rc fs=positron-drive: file=Docs/b space.txt unpin=true
rc fs=positron-drive: file=c.txt unpin=true
notify 3 files freed from the cache.
LOG
)
[[ $(cat "$TEST_LOG") == "$expected" ]] || fail "Unexpected actions for a full release: $(cat "$TEST_LOG")"

: > "$root/outside.txt"
: > "$TEST_LOG"
if "$control" release --notify "$root/outside.txt" 2>/dev/null; then fail 'Freed a file outside the drive.'; fi
grep -Fxq 'notify Select a file inside your Proton Drive mount.' "$TEST_LOG" && ! grep -q '^rc' "$TEST_LOG" ||
    fail "Unexpected actions for a file outside the drive: $(cat "$TEST_LOG")"

status=0
message=$("$control" release --notify 2>&1 >/dev/null) || status=$?
[[ "$status" == 2 && "$message" == 'Usage: '* ]] || fail "Release without a file: exit $status, $message"

# One file freed and one busy: singular counts.
: > "$TEST_LOG"
status=0
message=$(RELEASE_BUSY_FILE='c.txt' "$control" release "$HOME/ProtonDrive/Docs/a.txt" "$HOME/ProtonDrive/c.txt" 2>&1 >/dev/null) || status=$?
[[ "$status" == 3 && "$message" == '1 file freed from the cache; 1 is open or waiting to be uploaded. Try again later.' ]] ||
    fail "Singular release: exit $status, $message"

# An rclone error stops at that file: the files before it stay freed, later ones are not tried.
: > "$TEST_LOG"
status=0
message=$(RELEASE_FAIL_FILE='Docs/b space.txt' "$control" release --notify "${files[@]}" 2>&1 >/dev/null) || status=$?
[[ "$status" == 1 && "$message" == 'Files processed: 1 of 3.'* ]] || fail "Failed release: exit $status, $message"
grep -Fq 'rc fs=positron-drive: file=c.txt' "$TEST_LOG" && fail 'Went on past an rclone error.'
grep -q '^notify Files processed: 1 of 3.' "$TEST_LOG" || fail "No notification for a failed release: $(cat "$TEST_LOG")"

# The Places panel gets "Positron Drive" once, with our icon, only in an
# existing places file; a removed entry stays removed; turning the integration
# off removes our entry and icon but not an entry the user made.
places="$HOME/.local/share/user-places.xbel"
icon="$HOME/.local/share/icons/hicolor/scalable/places/positron-drive-place.svg"
printf '<svg><!-- Positron Drive --></svg>' > "$source/positron-drive-place.svg"
url="file://$HOME/ProtonDrive"
ours() { grep -c '<bookmark:icon name="positron-drive-place"/>' "$places" || :; }
APPDIR="$appdir" "$control" set-dolphin off >/dev/null
rm -f -- "$places"
APPDIR="$appdir" "$control" set-dolphin on >/dev/null
[[ ! -e "$places" ]] || fail 'A places file was created.'
cat > "$places" <<XBEL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xbel>
<xbel xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks">
 <bookmark href="file://$HOME">
  <title>Home</title>
  <info>
   <metadata owner="http://freedesktop.org">
    <bookmark:icon name="user-home"/>
   </metadata>
  </info>
 </bookmark>
</xbel>
XBEL
chmod 0644 "$places"
APPDIR="$appdir" "$control" dolphin-sync >/dev/null
APPDIR="$appdir" "$control" dolphin-sync >/dev/null
[[ $(ours) == 1 ]] && grep -Fq "<bookmark href=\"$url\">" "$places" && grep -Fq '<title>Positron Drive</title>' "$places" ||
    fail "The Places entry was not added once: $(cat "$places")"
[[ $(tail -n 1 "$places") == '</xbel>' && $(grep -c '<bookmark href=' "$places") == 2 ]] || fail 'The places file was damaged.'
[[ $(stat -c %a "$places") == 644 ]] || fail 'The places file lost its permissions.'
grep -Fq 'Positron Drive' "$icon" || fail 'The Places icon was not installed.'
# The user removes it from Dolphin: it is not added again.
awk -v url="$url" '$0 ~ "<bookmark href=\"" url "\">" { skip = 1 } !skip { print } /<\/bookmark>/ { skip = 0 }' \
    "$places" > "$places.edit" && mv "$places.edit" "$places"
APPDIR="$appdir" "$control" dolphin-sync >/dev/null
[[ $(ours) == 0 ]] || fail 'A removed Places entry came back.'
# Turning it off and on adds it again; off removes ours, keeps the user's own.
APPDIR="$appdir" "$control" set-dolphin off >/dev/null
APPDIR="$appdir" "$control" set-dolphin on >/dev/null
[[ $(ours) == 1 ]] || fail 'The Places entry was not added after turning the integration on again.'
# The entry is hidden while the drive is not mounted (the service's
# ExecStopPost) and shown when it mounts; one the user hid stays hidden.
ours_hidden() { awk -v url="$url" 'index($0, "<bookmark href=\"" url "\">") { b = 1 } b && /<IsHidden>true<\/IsHidden>/ { h = 1 } b && /<\/bookmark>/ { exit } END { exit !h }' "$places"; }
"$control" dolphin-place hide
ours_hidden || fail "The entry was not hidden: $(cat "$places")"
"$control" dolphin-place hide
[[ $(grep -c '<IsHidden>true</IsHidden>' "$places") == 1 ]] || fail 'Hiding twice added the flag twice.'
grep -Fq '<title>Home</title>' "$places" && [[ $(tail -n 1 "$places") == '</xbel>' ]] || fail 'Hiding damaged the places file.'
"$control" dolphin-place show
! ours_hidden || fail 'The entry was not shown again.'
"$control" dolphin-place show
! ours_hidden || fail 'Showing it again changed it.'
# Hidden by the user: the app neither marks nor shows it.
"$control" dolphin-place hide
"$control" dolphin-place show
awk -v url="$url" '{ print } index($0, "<bookmark href=\"" url "\">") { b = 1 } b && /<isSystemItem>/ { print "    <IsHidden>true</IsHidden>"; b = 0 }' \
    "$places" > "$places.edit" && mv "$places.edit" "$places"
"$control" dolphin-place hide
"$control" dolphin-place show
ours_hidden || fail 'An entry the user hid was shown.'
sed -i '/<IsHidden>true<\/IsHidden>/d' "$places"
if "$control" dolphin-place sideways 2>/dev/null; then fail 'An unknown dolphin-place argument was accepted.'; fi
sed -i "s#</xbel>#<bookmark href=\"$url\"><title>Mine</title></bookmark>\n</xbel>#" "$places"
APPDIR="$appdir" "$control" set-dolphin off >/dev/null
[[ $(ours) == 0 && ! -e "$icon" ]] || fail 'Turning off left the Places entry or icon.'
grep -Fq '<title>Mine</title>' "$places" && grep -Fq '<title>Home</title>' "$places" ||
    fail "Turning off removed other places: $(cat "$places")"
[[ $(tail -n 1 "$places") == '</xbel>' ]] || fail 'The places file was damaged when removing the entry.'

# Without Dolphin the integration is absent and nothing is installed.
nodolphin="$root/no-dolphin"
mkdir -p "$nodolphin"
for dir in ${PATH//:/ }; do
    for tool in "$dir"/*; do
        name=${tool##*/}
        [[ "$name" != dolphin && -x "$tool" && ! -e "$nodolphin/$name" ]] && ln -s "$tool" "$nodolphin/$name"
    done
done
test "$(PATH="$nodolphin" "$control" dolphin)" = absent || fail 'Dolphin is reported without Dolphin.'
printf '%s\n' 'The Dolphin integration installs, updates, turns off and cleans up, adds its Places entry, and pin/unpin/release work for the actions.'

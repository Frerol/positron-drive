#!/usr/bin/env bash
# Killing any process of the app ends the tray, so the app's scope empties and
# the drive is unmounted: the tray ends when AppRun (its parent) is killed and
# when the AppImage runtime (outside the scope) ends. Runs the real tray
# offscreen with a temporary HOME.
set -euo pipefail
export LANG=C QT_QPA_PLATFORM=offscreen
unset LANGUAGE LC_ALL LC_MESSAGES POSITRON_DRIVE_APPRUN_PID POSITRON_DRIVE_RUNTIME_PID

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
root=$(mktemp -d)
cleanup() {
    pkill -KILL -f "$root/tray" 2>/dev/null || :
    jobs -p | xargs -r kill -KILL 2>/dev/null || :
    rm -rf -- "$root"
}
trap cleanup EXIT
export HOME="$root/home" XDG_CONFIG_HOME="$root/config" XDG_RUNTIME_DIR="$root/runtime"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
chmod 0700 "$XDG_RUNTIME_DIR"
c++ -std=c++20 -Wall -Wextra -fPIC -o "$root/tray" "$project/app/tray.cpp" $(pkg-config --cflags --libs Qt6Widgets)
fail() { printf '%s\n' "$*" >&2; exit 1; }

# tray_pid PARENT_PID: the tray started by PARENT_PID (our stand-in AppRun).
tray_pid() {
    local pid
    for attempt in {1..50}; do
        pid=$(pgrep -P "$1" -f "$root/tray" || :)
        if [[ -n "$pid" ]]; then printf '%s\n' "$pid"; return; fi
        sleep .1
    done
    fail 'The tray did not start.'
}
# running PID: whether PID is alive. A zombie counts as ended: an orphan that
# died may never be reaped where PID 1 does not reap (container init).
running() {
    local state
    state=$(awk '{ print $3 }' "/proc/$1/stat" 2>/dev/null) || return 1
    [[ -n "$state" && "$state" != Z && "$state" != X ]]
}
# ends PID: waits up to 5 s for PID to end.
ends() {
    for attempt in {1..50}; do
        running "$1" || return 0
        sleep .1
    done
    return 1
}

# A stand-in AppRun: a shell that exports its PID and runs the tray as a child.
start_apprun() { # start_apprun [RUNTIME_PID]
    # SIGTERM is ignored here, as it may be in whatever starts the app (CI
    # runners do): an ignored disposition is inherited and must not stop the
    # tray from ending.
    POSITRON_DRIVE_RUNTIME_PID=${1:-} bash -c '
        trap "" TERM
        export POSITRON_DRIVE_APPRUN_PID=$$
        [[ -n "$POSITRON_DRIVE_RUNTIME_PID" ]] || unset POSITRON_DRIVE_RUNTIME_PID
        "$0" "$1"; sleep 600' "$root/tray" "$root/appdir" >/dev/null 2>&1 &
    printf '%s\n' "$!"
}

# Killing AppRun with SIGKILL ends the tray.
apprun=$(start_apprun)
tray=$(tray_pid "$apprun")
sleep .5
running "$tray" || fail 'The tray ended on its own.'
kill -KILL "$apprun"
ends "$tray" || fail 'The tray kept running after AppRun was killed.'

# The AppImage runtime (a process outside the scope) ending ends the tray.
sleep 600 >/dev/null 2>&1 &
runtime=$!
apprun=$(start_apprun "$runtime")
tray=$(tray_pid "$apprun")
sleep .5
running "$tray" || fail 'The tray ended while the runtime was running.'
kill -KILL "$runtime"
wait "$runtime" 2>/dev/null || :
ends "$tray" || fail 'The tray kept running after the AppImage runtime was killed.'
kill -KILL "$apprun" 2>/dev/null || :

# A runtime that is already gone when the tray starts ends it at once.
sleep 0 &
gone=$!
wait "$gone"
apprun=$(start_apprun "$gone")
tray=$(pgrep -P "$apprun" -f "$root/tray" || :)
if [[ -n "$tray" ]] && ! ends "$tray"; then fail 'The tray started although the runtime was gone.'; fi
kill -KILL "$apprun" 2>/dev/null || :
printf '%s\n' 'The tray ends when AppRun or the AppImage runtime is killed.'

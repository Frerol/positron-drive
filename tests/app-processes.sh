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

# Check the fallback's process identity without launching AppRun or a dialog.
(
    source "$project/app/AppRun"
    # A process name with a space and a closing parenthesis exercises stat parsing.
    bash -c 'printf "%s" "test ) runtime" > /proc/self/comm; while :; do sleep .1; done' &
    fallback_runtime=$!
    trap 'kill "$fallback_runtime" 2>/dev/null || :; wait "$fallback_runtime" 2>/dev/null || :' EXIT
    for attempt in {1..50}; do
        [[ $(cat "/proc/$fallback_runtime/comm") == "test ) runtime" ]] && break
        sleep .02
    done
    [[ $(cat "/proc/$fallback_runtime/comm") == "test ) runtime" ]] || fail 'Could not set the fake runtime name.'
    expected=$(sed 's/.*) //' "/proc/$fallback_runtime/stat" | cut -d ' ' -f 20)
    [[ -n "$expected" ]] || fail 'Could not read the fake runtime start time.'
    runtime_matches "$fallback_runtime" "$expected" || fail 'The fallback missed the original runtime.'
    if runtime_matches "$fallback_runtime" "$((expected + 1))"; then
        fail 'The fallback accepted a reused runtime PID.'
    fi
    runtime_matches "$fallback_runtime" '' || fail 'Without a start time, the fallback ended a running runtime.'
    kill "$fallback_runtime"
    wait "$fallback_runtime" 2>/dev/null || :
    trap - EXIT
    if runtime_matches "$fallback_runtime" "$expected"; then
        fail 'The fallback accepted an ended runtime.'
    fi
    if runtime_matches "$fallback_runtime" ''; then
        fail 'Without a start time, the fallback accepted an ended runtime.'
    fi
)
printf '%s\n' 'The fallback checks the runtime start time as well as its PID.'

# The AppImage runtime detaches, so it is not AppRun's parent: AppRun finds it
# by the file it runs and the pipe they share, also with a second copy running.
(
    source "$project/app/AppRun"
    appimage="$root/fake.AppImage"
    cp -- "$(readlink -f -- "$(command -v bash)")" "$appimage"
    mkfifo "$root/hold"
    exec 9<> "$root/hold"
    # Each stand-in runtime holds the write end of its own anonymous pipe and
    # its stand-in AppRun the read end; "read" on the FIFO keeps both alive.
    start_copy() {
        "$appimage" -c 'read -r <&9; :' 8> >(exec bash -c 'printf "%s\n" "$$" > "$1"; read -r <&9; :' _ "$1" 7<&0) &
        copy=$!
        for attempt in {1..50}; do [[ -s "$1" ]] && break; sleep .1; done
        copy_apprun=$(cat -- "$1")
    }
    start_copy "$root/first"; first=$copy first_apprun=$copy_apprun
    start_copy "$root/second"; second=$copy second_apprun=$copy_apprun
    trap 'kill "$first" "$second" "$first_apprun" "$second_apprun" 2>/dev/null || :' EXIT
    [[ $(find_runtime "$appimage" "$first_apprun" "$$") == "$first" ]] || fail 'AppRun did not find its runtime.'
    [[ $(find_runtime "$appimage" "$second_apprun" "$$") == "$second" ]] || fail 'AppRun found the runtime of another copy.'
    [[ $(find_runtime "$appimage" "$$" "$first") == "$first" ]] || fail 'A runtime that is the parent was not used.'
    if find_runtime "$appimage" "$$" "$$"; then fail 'AppRun took an unrelated process for its runtime.'; fi

    # The fallback menu's watcher reports the runtime's end, and gives up when
    # AppRun ends first instead of running forever.
    sleep 600 & apprun=$!
    sleep 0 & gone=$!
    wait "$gone"
    watch_runtime "$apprun" "$gone" '' || fail 'The watcher missed the end of the runtime.'
    kill "$apprun"; wait "$apprun" 2>/dev/null || :
    status=0
    timeout 10 bash -c 'source "$1"; watch_runtime "$2" "$3" ""' _ "$project/app/AppRun" "$apprun" "$first" || status=$?
    [[ "$status" == 1 ]] || fail 'The watcher outlived AppRun.'
)
printf '%s\n' 'AppRun finds its own AppImage runtime, and the fallback watcher ends with AppRun.'

#!/usr/bin/env bash
# Interface language rules of the controller: saved choice, system locale fallback,
# set-language, and translated messages.
set -euo pipefail

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
control="$project/app/protondrive-suite-control"
export HOME="$root/home" XDG_CONFIG_HOME="$root/config" XDG_RUNTIME_DIR="$root/runtime"
unset LANGUAGE LC_ALL LC_MESSAGES
setting="$XDG_CONFIG_HOME/protondrive-suite/language"
mkdir -p "$HOME"

expect() { # expect VALUE COMMAND...
    local got
    got=$("${@:2}")
    if [[ "$got" != "$1" ]]; then
        printf 'Expected "%s" from "%s", got "%s".\n' "$1" "${*:2}" "$got" >&2
        exit 1
    fi
}

expect en env LANG=C "$control" language
expect pt_BR env LANG=pt_BR.UTF-8 "$control" language
expect pt_BR env LANG=C LC_MESSAGES=pt_PT.UTF-8 "$control" language
expect en env LANG=pt_BR.UTF-8 LANGUAGE=en_US:pt_BR "$control" language

"$control" set-language en
test "$(cat "$setting")" = en
expect en env LANG=pt_BR.UTF-8 "$control" language
"$control" set-language pt_BR
expect pt_BR env LANG=C "$control" language
"$control" set-language system
test ! -e "$setting"
expect en env LANG=C "$control" language

if "$control" set-language fr 2>/dev/null; then exit 1; fi
test ! -e "$setting"

message() { env "$@" "$control" release /not/in/the/mount 2>&1 >/dev/null || :; }
expect 'Select a file inside your Proton Drive mount.' message LANG=C
expect 'Selecione um arquivo dentro da montagem do Proton Drive.' message LANG=pt_BR.UTF-8
printf '%s\n' 'Language selection, system fallback and translated controller messages verified.'

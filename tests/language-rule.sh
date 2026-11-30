#!/usr/bin/env bash
# Run the same language cases against all four production implementations.
set -euo pipefail
export LANG=C
unset LANGUAGE LC_ALL LC_MESSAGES

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
kf="${KF6_INCLUDE_DIR:-/usr/include/KF6}"
dolphin=1
if [[ ${SKIP_KF6:-0} == 1 ]]; then
    printf 'SKIP_KF6=1: Dolphin language probe skipped.\n' >&2
    dolphin=0
else
    for header in KIOWidgets/KAbstractFileItemActionPlugin KIOCore/KFileItemListProperties KCoreAddons/KPluginFactory; do
        if [[ ! -r "$kf/$header" ]]; then
            printf 'Dolphin language probe requires KF6 headers; missing %s.\n' "$kf/$header" >&2
            printf 'Set SKIP_KF6=1 to explicitly opt out of the Dolphin probe.\n' >&2
            exit 1
        fi
    done
fi

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
cd "$root"
widgets=$(pkg-config --cflags --libs Qt6Widgets)
cat > tray-probe.cpp <<'CPP'
#define main positron_drive_main
#include "tray.cpp"
#undef main
#include <iostream>

int main()
{
    std::cout << language::effective(language::saved()).toStdString() << '\n';
}
CPP
c++ -std=c++20 -Wall -Wextra -fPIC -I"$project/app" tray-probe.cpp -o tray-probe $widgets

if (( dolphin )); then
    # Include the actual plugin so the probe calls the same function as its menu.
    cp "$project/app/dolphin/"{offline-actions.cpp,offline-actions.json} .
    moc="$(qmake6 -query QT_HOST_LIBEXECS)/moc"
    "$moc" -I"$kf/KCoreAddons" $(pkg-config --cflags-only-I Qt6Widgets) \
        offline-actions.cpp -o offline-actions.moc
    cat > dolphin-probe.cpp <<'CPP'
#include "offline-actions.cpp"
#include <iostream>

int main()
{
    std::cout << (portuguese() ? "pt_BR" : "en") << '\n';
}
CPP
    c++ -std=c++20 -Wall -Wextra -fPIC dolphin-probe.cpp -o dolphin-probe \
        -I"$kf/KIOWidgets" -I"$kf/KIOCore" -I"$kf/KIO" -I"$kf/KCoreAddons" \
        $widgets -lKF6KIOWidgets -lKF6KIOCore -lKF6CoreAddons
fi

cat > pin-probe.py <<'PY'
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
import sys

loader = SourceFileLoader("positron_drive_pin", sys.argv[1])
module = module_from_spec(spec_from_loader(loader.name, loader))
loader.exec_module(module)
print("pt_BR" if module.portuguese() else "en")
PY

variables=(LANGUAGE LC_ALL LC_MESSAGES LANG)
failed=0
cases=0
expect() {
    local implementation=$1 got status
    shift
    if got=$("${case_env[@]}" "$@"); then
        if [[ "$got" == "$expected" ]]; then return; fi
        printf '%s / %s: expected %s, got %q\n' "$implementation" "$name" "$expected" "$got" >&2
    else
        status=$?
        printf '%s / %s: probe exited with status %s\n' "$implementation" "$name" "$status" >&2
    fi
    failed=1
}

# A dash means unset or absent. An empty column means an empty variable or file.
# Saved choices use printf escapes to express whitespace and first-line cases.
while IFS='|' read -r name expected config saved language all messages lang; do
    cases=$((cases + 1))
    home="$root/$name/home"
    absolute="$root/$name/config"
    case_env=(env -i "PATH=$PATH" "HOME=$home" "XDG_RUNTIME_DIR=$root")
    case "$config" in
        absolute) case_env+=("XDG_CONFIG_HOME=$absolute"); setting="$absolute" ;;
        relative|empty|unset)
            setting="$home/.config"
            case "$config" in
                relative)
                    case_env+=("XDG_CONFIG_HOME=$name/relative")
                    mkdir -p "$name/relative/positron-drive"
                    printf 'en\n' > "$name/relative/positron-drive/language"
                    ;;
                empty) case_env+=("XDG_CONFIG_HOME=") ;;
            esac
            ;;
    esac
    mkdir -p "$home" "$setting/positron-drive"
    if [[ "$saved" != - ]]; then printf '%b' "$saved" > "$setting/positron-drive/language"; fi
    values=("$language" "$all" "$messages" "$lang")
    for i in "${!variables[@]}"; do
        if [[ "${values[i]}" != - ]]; then case_env+=("${variables[i]}=${values[i]}"); fi
    done

    expect controller "$project/app/positron-drive-control" language
    expect tray ./tray-probe
    if (( dolphin )); then expect Dolphin ./dolphin-probe; fi
    expect 'Python helper' python3 -I -B pin-probe.py "$project/app/dolphin/positron-drive-pin"
done <<'CASES'
all-unset|en|absolute|-|-|-|-|-
all-empty|en|absolute|||||
saved-en|en|absolute|en\n|pt_BR.UTF-8|-|-|-
saved-pt|pt_BR|absolute|pt_BR\n|-|-|-|C
invalid|pt_BR|absolute|invalid\n|-|-|-|pt_BR.UTF-8
empty|pt_BR|absolute||-|-|-|pt_BR.UTF-8
space-tab|pt_BR|absolute| \tpt_BR\t \n|-|-|-|C
space-tab-en|en|absolute|\ten \t|-|-|-|pt_BR.UTF-8
nbsp|en|absolute|\xc2\xa0pt_BR\xc2\xa0\n|-|-|-|C
carriage-return|en|absolute|pt_BR\r\n|-|-|-|C
first-line|en|absolute|en\npt_BR\n|-|-|-|pt_BR.UTF-8
empty-first-line|en|absolute|\npt_BR\n|-|-|-|C
lang-pt-br|pt_BR|absolute|-|-|-|-|pt_BR.UTF-8
lang-pt-pt|pt_BR|absolute|-|-|-|-|pt_PT.UTF-8
lang-en|en|absolute|-|-|-|-|en_US.UTF-8
lang-c|en|absolute|-|-|-|-|C
language-list-pt|pt_BR|absolute|-|pt_BR:en|-|-|C
language-list-en|en|absolute|-|en:pt_BR|-|-|pt_BR.UTF-8
language-over-lang|en|absolute|-|en|-|-|pt_BR.UTF-8
language-over-lc-all|pt_BR|absolute|-|pt_PT.UTF-8|C|-|-
empty-language-entry|pt_BR|absolute|-|:en|-|pt_PT.UTF-8|C
lc-all-over-messages|en|absolute|-||C|pt_BR.UTF-8|pt_BR.UTF-8
lc-messages-over-lang|pt_BR|absolute|-|-||pt_PT.UTF-8|en_US.UTF-8
empty-lc-messages|pt_BR|absolute|-|-|-||pt_BR.UTF-8
lc-all-colon|en|absolute|-|-|:pt_BR|pt_BR.UTF-8|-
lc-messages-colon|en|absolute|-|-|-|:pt_BR|pt_BR.UTF-8
relative-config|pt_BR|relative|pt_BR\n|-|-|-|C
unset-config|pt_BR|unset|pt_BR\n|-|-|-|C
empty-config|pt_BR|empty|pt_BR\n|-|-|-|C
CASES

if (( failed )); then exit 1; fi
printf 'Interface language rule verified in %s cases across %s implementations.\n' "$cases" "$((3 + dolphin))"

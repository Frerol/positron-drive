#!/usr/bin/env bash
# Builds the Dolphin integration (overlay and context-menu plugins) against the
# host's Qt 6 and KF6 into APPDIR/usr/lib/positron-drive/dolphin, the layout the
# controller installs from (`control dolphin-sync`, with APPDIR set):
#
#   usr/lib/positron-drive/dolphin/kept.svg, temporary.svg, partial.svg the drive-*.svg badges and the Places icon
#   usr/lib/positron-drive/dolphin/plugins/kf6/overlayicon/positron-drive-overlay.so
#   usr/lib/positron-drive/dolphin/plugins/kf6/kfileitemaction/positron-drive-offline-actions.so
#
# Used by scripts/build-appimage.sh. For development, build into a folder and
# install from it: `scripts/build-dolphin-plugins.sh DIR && APPDIR=DIR
# ~/.local/share/positron-drive/bin/positron-drive-control dolphin-sync`.
# Needs the KF6 KIO and KCoreAddons development files, Qt 6 Widgets and
# Concurrent, qmake6 and a C++20 compiler.
set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'Usage: %s APPDIR\n' "$0" >&2
    exit 2
fi
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
mkdir -p -- "$1"
dest="$(cd -- "$1" && pwd)/usr/lib/positron-drive/dolphin"
kf="${KF6_INCLUDE_DIR:-/usr/include/KF6}"
moc="$(qmake6 -query QT_HOST_LIBEXECS)/moc"
for header in KIOCore/KOverlayIconPlugin KIOWidgets/KAbstractFileItemActionPlugin KCoreAddons/KPluginFactory; do
    [[ -f "$kf/$header" ]] ||
        { printf 'Missing %s: install the KF6 KIO and KCoreAddons development files.\n' "$kf/$header" >&2; exit 1; }
done

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$project/app/dolphin/"{overlay.cpp,offline-actions.cpp,offline-actions.json} "$work/"
(
    cd "$work"
    "$moc" overlay.cpp -o overlay.moc
    c++ -std=c++20 -Wall -Wextra -O2 -shared -fPIC -Wl,--no-undefined overlay.cpp \
        -o positron-drive-overlay.so -I"$kf/KIOCore" -I"$kf/KIO" \
        $(pkg-config --cflags --libs Qt6Core Qt6Gui Qt6DBus Qt6Concurrent) -lKF6KIOCore
    "$moc" -I"$kf/KCoreAddons" $(pkg-config --cflags-only-I Qt6Widgets) \
        offline-actions.cpp -o offline-actions.moc
    c++ -std=c++20 -Wall -Wextra -O2 -shared -fPIC -Wl,--no-undefined offline-actions.cpp \
        -o positron-drive-offline-actions.so -I"$kf/KIOWidgets" -I"$kf/KIOCore" \
        -I"$kf/KIO" -I"$kf/KCoreAddons" \
        $(pkg-config --cflags --libs Qt6Widgets Qt6Concurrent) -lKF6KIOWidgets -lKF6KIOCore -lKF6CoreAddons
)
install -D -m 0644 "$work/positron-drive-overlay.so" "$dest/plugins/kf6/overlayicon/positron-drive-overlay.so"
install -D -m 0644 "$work/positron-drive-offline-actions.so" \
    "$dest/plugins/kf6/kfileitemaction/positron-drive-offline-actions.so"
install -m 0644 "$project/app/dolphin/"{kept.svg,temporary.svg,partial.svg,positron-drive-place.svg} "$project/app/dolphin/"drive-*-{light,dark}.svg "$dest/"
printf 'Dolphin plugins built into %s\n' "$dest"

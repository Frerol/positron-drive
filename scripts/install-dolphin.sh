#!/usr/bin/env bash
set -euo pipefail

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
data="${XDG_DATA_HOME:-$HOME/.local/share}"
dest="$data/positron-drive-dolphin"
bin="$HOME/.local/bin"
launcher="$bin/dolphin-positron-drive"
desktop="$data/applications/org.kde.dolphin.desktop"
kf="${KF6_INCLUDE_DIR:-/usr/include/KF6}"
moc="$(qmake6 -query QT_HOST_LIBEXECS)/moc"
# An integration installed by v0.3.0 and earlier, under the old name, is replaced.
old_launcher="$bin/dolphin-protondrive"
if [[ -e "$desktop" ]] && grep -Fxq "Exec=$old_launcher %u" "$desktop"; then
    rm -f -- "$desktop"
fi
rm -rf -- "$old_launcher" "$bin/protondrive-dolphin-pin" "$data/protondrive-dolphin"
if [[ -e "$desktop" ]] && ! grep -Fxq "Exec=$launcher %u" "$desktop"; then
    printf '%s\n' 'A custom Dolphin launcher already exists. Review it before installing the plugin.' >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$project/app/dolphin/"{overlay.cpp,offline-actions.cpp,offline-actions.json} "$work/"
cd "$work"
"$moc" overlay.cpp -o overlay.moc
c++ -std=c++20 -Wall -Wextra -shared -fPIC -Wl,--no-undefined overlay.cpp \
    -o positron-drive-overlay.so -I"$kf/KIOCore" -I"$kf/KIO" \
    $(pkg-config --cflags --libs Qt6Core Qt6Concurrent) -lKF6KIOCore
"$moc" -I"$kf/KCoreAddons" $(pkg-config --cflags-only-I Qt6Widgets) \
    offline-actions.cpp -o offline-actions.moc
c++ -std=c++20 -Wall -Wextra -shared -fPIC -Wl,--no-undefined offline-actions.cpp \
    -o positron-drive-offline-actions.so -I"$kf/KIOWidgets" -I"$kf/KIOCore" \
    -I"$kf/KIO" -I"$kf/KCoreAddons" \
    $(pkg-config --cflags --libs Qt6Widgets) -lKF6KIOWidgets -lKF6KIOCore -lKF6CoreAddons

mkdir -p "$dest/plugins/kf6/"{overlayicon,kfileitemaction} "$data/applications" "$bin"
install -m 0644 "$project/app/dolphin/"{overlay.cpp,complete.svg,incomplete.svg} "$dest/"
install -m 0755 "$project/app/dolphin/positron-drive-pin" "$bin/"
for library in overlayicon/positron-drive-overlay.so kfileitemaction/positron-drive-offline-actions.so; do
    install -m 0755 "${library##*/}" "$dest/plugins/kf6/$library.new"
    mv -fT -- "$dest/plugins/kf6/$library.new" "$dest/plugins/kf6/$library"
done

cat > "$launcher" <<'EOF'
#!/bin/sh
plugin_dir="${XDG_DATA_HOME:-$HOME/.local/share}/positron-drive-dolphin/plugins"
export QT_PLUGIN_PATH="$plugin_dir${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
exec /usr/bin/dolphin "$@"
EOF
chmod 0755 "$launcher"
if [[ ! -e "$desktop" ]]; then
    sed "s|^Exec=dolphin %u$|Exec=$launcher %u|" /usr/share/applications/org.kde.dolphin.desktop > "$desktop"
fi
grep -Fxq "Exec=$launcher %u" "$desktop"
kbuildsycoca6
printf '%s\n' 'Reopen Dolphin from the application menu to load the cache badges and actions.'

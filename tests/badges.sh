#!/usr/bin/env bash
# Which Dolphin badge a file gets (app/dolphin/overlay.cpp), from a fake cache:
# kept (whole file cached and pinned), temporary (whole file cached, not
# pinned) or partial (only part of it, or none, cached). Builds the real
# plugin source, so it needs Qt 6 and the KF6 KIO headers like the plugin.
set -euo pipefail
export LANG=C

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
kf="${KF6_INCLUDE_DIR:-/usr/include/KF6}"
[[ -f "$kf/KIOCore/KOverlayIconPlugin" ]] ||
    { printf 'Missing %s: install the KF6 KIO development files.\n' "$kf/KIOCore/KOverlayIconPlugin" >&2; exit 1; }
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
cd "$root"

cp "$project/app/dolphin/overlay.cpp" .
moc="$(qmake6 -query QT_HOST_LIBEXECS)/moc"
"$moc" overlay.cpp -o overlay.moc
cat > probe.cpp <<'CPP'
#include "overlay.cpp"
#include <iostream>

// probe CACHE PATH...: prints the badge file name (or "none") for each path.
int main(int argc, char **argv)
{
    const QString cache = QString::fromLocal8Bit(argv[1]);
    const QSet<QString> pins = pinnedPaths(cache);
    for (int i = 2; i < argc; ++i) {
        const QString path = QString::fromLocal8Bit(argv[i]);
        const QFileInfo file(path);
        const QStringList badge = icons(inspect(path, cache, file.isFile() ? file.size() : -1, pins));
        std::cout << (badge.isEmpty() ? "none" : QFileInfo(badge.first()).fileName().toStdString()) << '\n';
    }
}
CPP
c++ -std=c++20 -Wall -Wextra -Wno-subobject-linkage -fPIC probe.cpp -o probe -I"$kf/KIOCore" -I"$kf/KIO" \
    $(pkg-config --cflags --libs Qt6Core Qt6Concurrent) -lKF6KIOCore

export HOME="$root/home"
drive="$HOME/ProtonDrive"
cache="$root/cache"
mkdir -p "$drive" "$cache/vfs/positron-drive" "$cache/vfsMeta/positron-drive" "$cache/vfsPins"
# cached NAME RANGES: a 10-byte file in the drive, its cache copy and metadata.
cached() {
    printf '0123456789' > "$drive/$1"
    printf '0123456789' > "$cache/vfs/positron-drive/$1"
    printf '{"Size":10,"Rs":%s}' "$2" > "$cache/vfsMeta/positron-drive/$1"
}
cached kept '[{"Pos":0,"Size":10}]'
cached temporary '[{"Pos":0,"Size":4},{"Pos":4,"Size":6}]'
cached partial '[{"Pos":0,"Size":4}]'
cached refreshing '[{"Pos":0,"Size":4}]'
printf '0123456789' > "$drive/remote-only"
printf '%s' '{"kept":true,"refreshing":true,"unpinned":false}' > "$cache/vfsPins/positron-drive.json"

expected=$'kept.svg\ntemporary.svg\npartial.svg\npartial.svg\npartial.svg\nnone'
got=$(./probe "$cache" "$drive/kept" "$drive/temporary" "$drive/partial" "$drive/refreshing" \
    "$drive/remote-only" "$drive/missing")
if [[ "$got" != "$expected" ]]; then
    printf 'Unexpected badges.\nExpected:\n%s\nGot:\n%s\n' "$expected" "$got" >&2
    exit 1
fi
for badge in kept temporary partial; do
    [[ -f "$project/app/dolphin/$badge.svg" ]] || { printf 'Missing app/dolphin/%s.svg\n' "$badge" >&2; exit 1; }
done
printf '%s\n' 'Dolphin badges: kept when pinned, temporary when only cached, partial otherwise.'

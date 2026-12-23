#!/usr/bin/env bash
# Which Dolphin badge a file or folder gets (app/dolphin/overlay.cpp), from a fake cache:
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
// probe --drive: prints the badges of ~/ProtonDrive itself, first through the
// plugin's own refresh (no mount in the test), then for each mount state.
int main(int argc, char **argv)
{
    const auto name = [](Status status) {
        const QStringList badge = icons(status);
        return badge.isEmpty() ? std::string("none") : QFileInfo(badge.first()).fileName().toStdString();
    };
    if (QString::fromLocal8Bit(argv[1]) == "--changes") {
        // --changes FILE OFFSET: the new offset, then the folders to reload.
        const ChangedDirs changes = readChangedDirs(QString::fromLocal8Bit(argv[2]), QByteArray(argv[3]).toLongLong());
        std::cout << changes.offset << '\n';
        for (const QUrl &url : changes.urls) {
            const QString path = url.toLocalFile();
            std::cout << (path == mountPath() ? std::string("<drive>") : path.mid(mountPath().size() + 1).toStdString()) << '\n';
        }
        return 0;
    }
    if (QString::fromLocal8Bit(argv[1]) == "--drive-dark") {
        // In a dark colour scheme the badge is the dark tray icon.
        QGuiApplication app(argc, argv);
        QPalette palette;
        palette.setColor(QPalette::Window, QColor(0x20, 0x20, 0x20));
        palette.setColor(QPalette::WindowText, QColor(0xFC, 0xFC, 0xFC));
        QGuiApplication::setPalette(palette);
        std::cout << name(driveStatus(true, "ok")) << '\n' << name(driveStatus(false, "")) << '\n';
        return 0;
    }
    if (QString::fromLocal8Bit(argv[1]) == "--drive") {
        std::cout << name(inspectPaths({{mountPath(), {}}}).value(mountPath()).status) << '\n';
        for (const auto &[mounted, state] : {std::pair{true, "ok"}, std::pair{true, ""}, std::pair{true, "offline"},
                                             std::pair{true, "disconnected"},
                                             std::pair{true, "signin"}, std::pair{true, "failed"},
                                             std::pair{false, "offline"}}) {
            std::cout << name(driveStatus(mounted, state)) << '\n';
        }
        return 0;
    }
    const QString cache = QString::fromLocal8Bit(argv[1]);
    const QSet<QString> pins = pinnedPaths(cache);
    for (int i = 2; i < argc; ++i) {
        const QString path = QString::fromLocal8Bit(argv[i]);
        const QFileInfo file(path);
        const Status status = file.isDir()
            ? inspectFolder(path.mid(mountPath().size() + 1), cache, pins)
            : inspect(path, cache, file.isFile() ? file.size() : -1, pins);
        const QStringList badge = icons(status);
        std::cout << (badge.isEmpty() ? "none" : QFileInfo(badge.first()).fileName().toStdString()) << '\n';
    }
}
CPP
c++ -std=c++20 -Wall -Wextra -Wno-subobject-linkage -fPIC probe.cpp -o probe -I"$kf/KIOCore" -I"$kf/KIO" \
    $(pkg-config --cflags --libs Qt6Core Qt6Gui Qt6DBus Qt6Concurrent) -lKF6KIOCore

export HOME="$root/home" XDG_CONFIG_HOME="$root/config"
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
# Only the folders being probed need to exist in the fake mount.
mkdir -p "$drive"/{all-kept/nested,mixed,partly-cached,with-listing,listing-only,pin-only,empty,size-changed}
mkdir -p "$cache"/{vfs,vfsMeta}/positron-drive/{all-kept/nested,mixed,partly-cached,with-listing,size-changed}
for name in all-kept/nested/.kept mixed/kept mixed/temporary partly-cached/item with-listing/kept size-changed/item; do
    printf '0123456789' > "$cache/vfs/positron-drive/$name"
    printf '%s' '{"Size":10,"Rs":[{"Pos":0,"Size":10}]}' > "$cache/vfsMeta/positron-drive/$name"
done
printf '%s' '{"Size":10,"Rs":[{"Pos":0,"Size":4}]}' > "$cache/vfsMeta/positron-drive/partly-cached/item"
printf '%s' '{"all-kept/nested/.kept":true,"mixed/kept":true,"with-listing/kept":true,"pin-only/nested/file":true,"empty-neighbor/file":true}' \
    > "$cache/vfsPins/positron-drive.json"

snapshot() {
    local remote_key path_key
    read -r remote_key _ < <(printf '%s' 'positron-drive:' | sha256sum)
    read -r path_key _ < <(printf '%s' "$1" | sha256sum)
    mkdir -p "$cache/vfsDirs/positron-drive/$remote_key"
    printf '{"path":"%s","entries":%s}' "$(printf '%s' "$1" | base64 -w0)" "$2" \
        > "$cache/vfsDirs/positron-drive/$remote_key/$path_key.json"
}
# Go encodes the snapshot's byte-array paths and names as Base64.
snapshot with-listing '[{"n":"bmVzdGVk","d":true}]'
snapshot with-listing/nested '[{"n":"cmVtb3RlLW9ubHk="}]'
snapshot listing-only '[{"n":"cmVtb3RlLW9ubHk=","s":10}]'
snapshot size-changed '[{"n":"aXRlbQ==","s":11}]'

expected=$'kept.svg\ntemporary.svg\npartial.svg\npartial.svg\nnone\npartial.svg\nnone\npartial.svg'
got=$(./probe "$cache" "$drive"/{all-kept,mixed,partly-cached,with-listing,listing-only,pin-only,empty,size-changed})
if [[ "$got" != "$expected" ]]; then
    printf 'Unexpected folder badges.\nExpected:\n%s\nGot:\n%s\n' "$expected" "$got" >&2
    exit 1
fi

# ~/ProtonDrive itself shows the drive's state like the tray's circle: not
# mounted here; mounted, offline, disconnected, expired session; a failed backend while
# mounted keeps the mounted badge, and offline without the mount is unmounted.
expected=$'drive-unmounted-light.svg\ndrive-mounted-light.svg\ndrive-mounted-light.svg\ndrive-offline-light.svg\ndrive-offline-light.svg\ndrive-error-light.svg\ndrive-mounted-light.svg\ndrive-unmounted-light.svg'
got=$(./probe --drive)
if [[ "$got" != "$expected" ]]; then
    printf 'Unexpected drive badges.\nExpected:\n%s\nGot:\n%s\n' "$expected" "$got" >&2
    exit 1
fi
got=$(QT_QPA_PLATFORM=offscreen ./probe --drive-dark)
[[ "$got" == $'drive-mounted-dark.svg\ndrive-unmounted-dark.svg' ]] ||
    { printf 'Unexpected drive badges in a dark colour scheme: %s\n' "$got" >&2; exit 1; }

# Folders reported by Drive events are reloaded with their parents, each
# once; bad paths are skipped, an incomplete record waits, and a file started
# afresh is read from the start.
changes="$root/changed-dirs"
printf 'a/b\0a/c\0\0bad/../x\0/abs\0a//b\0top\0a/b\0part' > "$changes"
expected=$'36\n<drive>\na\na/b\na/c\ntop'
got=$(./probe --changes "$changes" 0)
[[ "$got" == "$expected" ]] || { printf 'Unexpected folders to reload:\n%s\n' "$got" >&2; exit 1; }
printf 'ial\0' >> "$changes"
[[ $(./probe --changes "$changes" 36) == $'44\n<drive>\npartial' ]] || { printf '%s\n' 'The incomplete record was not read later.' >&2; exit 1; }
printf 'new\0' > "$changes"
[[ $(./probe --changes "$changes" 44) == $'4\n<drive>\nnew' ]] || { printf '%s\n' 'A restarted file was not read from the start.' >&2; exit 1; }
[[ $(./probe --changes "$root/missing" 12) == 0 ]] || { printf '%s\n' 'A missing file did not reset the offset.' >&2; exit 1; }

for badge in kept temporary partial drive-{mounted,unmounted,offline,error}-{light,dark}; do
    [[ -f "$project/app/dolphin/$badge.svg" ]] || { printf 'Missing app/dolphin/%s.svg\n' "$badge" >&2; exit 1; }
done
printf '%s\n' 'Dolphin file, folder and drive badges passed against the fake cache.'

#!/usr/bin/env bash
set -euo pipefail

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
version=$(bash "$project/app/positron-drive-control" version)
out=${1:-"$project/dist"}
mkdir -p -- "$out"
out=$(cd -- "$out" && pwd)
artifact=PositronDrive-linux-x86_64.AppImage
# Where AppImage updaters (Gear Lever, AppImageUpdate) look for newer releases:
# the .zsync file attached to the latest GitHub release. It only works once the
# repository is public.
update_information="gh-releases-zsync|Frerol|positron-drive|latest|PositronDrive-*x86_64.AppImage.zsync"
if [[ -e "$out/$artifact" || -e "$out/$artifact.sha256" || -e "$out/$artifact.zsync" ]]; then
    printf 'The output files already exist in %s. Use an empty build directory.\n' "$out" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
app="$work/PositronDrive.AppDir"
go_cmd=${GO:-go}
wrapper_commit=9f74ae53f47bd7a99304c2353f9d756e9cb91e78
rclone_version=v1.76.0
rclone_commit=e982ff36668f5130d94b4f70409babb3d964df42
command -v rsvg-convert >/dev/null ||
    { printf '%s\n' 'Install rsvg-convert (librsvg) to render the app icon.' >&2; exit 1; }
mkdir -p "$app/usr/bin" "$app/usr/share/licenses" "$app/usr/share/source"

download() {
    local url=$1 target=$2 algorithm=$3 digest=$4
    curl --fail --silent --show-error --location --retry 2 --max-time 180 -o "$target" "$url"
    printf '%s  %s\n' "$digest" "$target" | "${algorithm}sum" -c
}

git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$rclone_version" \
    https://github.com/rclone/rclone.git "$work/rclone"
test "$(git -C "$work/rclone" rev-parse HEAD)" = "$rclone_commit"
git -C "$work/rclone" apply --check "$project/patches/vfs-evict-file.patch"
git -C "$work/rclone" apply "$project/patches/vfs-evict-file.patch"
git -C "$work/rclone" apply --check "$project/patches/vfs-pin-file.patch"
git -C "$work/rclone" apply "$project/patches/vfs-pin-file.patch"
git -C "$work/rclone" apply --check "$project/patches/vfs-offline.patch"
git -C "$work/rclone" apply "$project/patches/vfs-offline.patch"
git -C "$work/rclone" apply --check "$project/patches/protondrive-keep-session.patch"
git -C "$work/rclone" apply "$project/patches/protondrive-keep-session.patch"
(
    cd "$work/rclone"
    CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GOAMD64=v1 "$go_cmd" build -trimpath \
        -ldflags "-s -w -X github.com/rclone/rclone/fs.Version=$rclone_version-positron-drive" \
        -o "$app/usr/bin/rclone-protondrive" .
)
git init --quiet "$work/wrapper"
git -C "$work/wrapper" fetch --quiet --depth 1 \
    https://github.com/danslabs/protondrive-for-linux.git "$wrapper_commit"
git -C "$work/wrapper" checkout --quiet --detach FETCH_HEAD
test "$(git -C "$work/wrapper" rev-parse HEAD)" = "$wrapper_commit"
(
    cd "$work/wrapper"
    CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GOAMD64=v1 "$go_cmd" build -trimpath \
        -ldflags '-s -w' -o "$app/usr/bin/protondrive" ./cmd/protondrive
)

download https://proton.me/download/drive/cli/0.9.0/linux-x64/proton-drive \
    "$app/usr/bin/proton-drive" sha512 \
    3533025ba69ae112b64e3e01fbcc1ad0688136a4043f6cf6a72886967d85fdcd9ec235479c2e113171614be5225bfba93427509a05ca5aa6071d924fa7e91ca8
chmod 0755 "$app/usr/bin/proton-drive"
download https://raw.githubusercontent.com/ProtonDriveApps/sdk/cli/v0.9.0/LICENSE.md \
    "$app/usr/share/licenses/proton-drive.txt" sha256 \
    0ce1c7dc272b2b5f86de58045d87dbfdec582fdce352a4a41cc8c56bff51c6f5

install -m 0755 "$project/app/AppRun" "$app/AppRun"
install -m 0755 "$project/app/positron-drive-control" "$app/usr/bin/"
install -m 0644 "$project/app/positron-drive.service" "$app/usr/share/"
install -m 0644 "$project/app/positron-drive.desktop" "$project/docs/appimage-guide.md" "$app/"
printf 'X-AppImage-Version=%s\n' "$version" >> "$app/positron-drive.desktop"
icons="$app/usr/share/icons/hicolor"
install -D -m 0644 "$project/app/positron-drive.svg" "$icons/scalable/apps/positron-drive.svg"
# The colour app icon, and the monochrome tray icons for light and dark colour
# schemes. appIcon() in app/tray.cpp loads the same sizes.
for size in 16 22 24 32 48 64 128 256; do
    mkdir -p "$icons/${size}x${size}/apps"
    for name in positron-drive positron-drive-tray-light positron-drive-tray-dark; do
        rsvg-convert -w "$size" -h "$size" -o "$icons/${size}x${size}/apps/$name.png" \
            "$project/app/$name.svg"
    done
done
install -m 0644 "$icons/256x256/apps/positron-drive.png" "$app/positron-drive.png"
install -m 0644 "$project/LICENSE" "$app/usr/share/licenses/positron-drive.txt"
install -m 0644 "$work/rclone/COPYING" "$app/usr/share/licenses/rclone.txt"
install -m 0644 "$work/wrapper/LICENSE" "$app/usr/share/licenses/protondrive.txt"
# Notices of the Go standard library and of every module linked into the two
# Go binaries; fails if a module ships none.
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GO="$go_cmd" "$project/scripts/go-licenses.sh" \
    "$work/rclone" . "$app/usr/share/licenses/rclone-modules"
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GO="$go_cmd" "$project/scripts/go-licenses.sh" \
    "$work/wrapper" ./cmd/protondrive "$app/usr/share/licenses/protondrive-modules"
install -m 0644 "$project/app/tray.cpp" "$project/app/dolphin/"{overlay.cpp,offline-actions.cpp,offline-actions.json} \
    "$project/patches/"{vfs-evict-file,vfs-pin-file,vfs-offline,protondrive-keep-session}.patch \
    "$app/usr/share/source/"
git -C "$work/wrapper" archive --format=tar.gz --prefix=protondrive-source/ HEAD \
    > "$app/usr/share/source/protondrive-source.tar.gz"
c++ -std=c++20 -Wall -Wextra -O2 -fPIC -o "$app/usr/bin/positron-drive-tray" \
    -DPOSITRON_DRIVE_VERSION="\"$version\"" "$project/app/tray.cpp" $(pkg-config --cflags --libs Qt6Widgets)
# The Dolphin integration, built against the host's Qt 6 and KF6 like the tray;
# the controller installs it from the AppImage (dolphin-sync).
"$project/scripts/build-dolphin-plugins.sh" "$app"
desktop-file-validate "$app/positron-drive.desktop"
bash -n "$app/AppRun"
bash -n "$app/usr/bin/positron-drive-control"

download https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage \
    "$work/appimagetool" sha256 e8c1169c4af66c3184d7ee110713d4be04befe671fa358e2c1591ee840553b03
download https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-x86_64 \
    "$work/runtime" sha256 617aa77314d57c8b8e4fae9c3f0b35af7b30d5529cb69e98f64f92510ed98a46
chmod 0755 "$work/appimagetool"
# With update information, appimagetool also writes $artifact.zsync, using the
# zsyncmake it bundles, into the current directory: run it in $work.
(
    cd "$work"
    ARCH=x86_64 "$work/appimagetool" --appimage-extract-and-run --runtime-file "$work/runtime" \
        -u "$update_information" "$app" "$work/$artifact"
)
test -s "$work/$artifact.zsync"

(
    cd "$work"
    sha256sum "$artifact" > "$artifact.sha256"
)
install -m 0755 "$work/$artifact" "$out/$artifact"
install -m 0644 "$work/$artifact.sha256" "$out/$artifact.sha256"
install -m 0644 "$work/$artifact.zsync" "$out/$artifact.zsync"
printf 'AppImage, checksum and zsync file written to %s\n' "$out"

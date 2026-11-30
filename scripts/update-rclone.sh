#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
target="${RCLONE_PROTONDRIVE_BIN_DIR:-$HOME/.local/bin}"
binary="$target/rclone-protondrive"
previous="$binary.previous"
go_cmd="${GO:-go}"
work=
candidate=
backup=

cleanup() {
    [[ -z "$candidate" ]] || rm -f -- "$candidate"
    [[ -z "$backup" ]] || rm -f -- "$backup"
    [[ -z "$work" ]] || rm -rf -- "$work"
}
trap cleanup EXIT

if [[ ${1:-} == --rollback && $# == 1 ]]; then
    test -x "$previous" || { printf 'No previous binary at %s\n' "$previous" >&2; exit 1; }
    candidate=$(mktemp "$target/.rclone-protondrive.XXXXXX")
    install -m 0755 "$previous" "$candidate"
    mv -fT -- "$candidate" "$binary"
    printf 'Previous version restored. It takes effect on the next mount.\n'
    exit 0
fi

tag="${1:-}"
mode="${2:-}"
if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ || $# -gt 2 ||
      ( -n "$mode" && "$mode" != --test-only ) ]]; then
    printf 'Usage: %s vX.Y.Z [--test-only] | --rollback\n' "$0" >&2
    exit 2
fi
command -v "$go_cmd" >/dev/null
work=$(mktemp -d)
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$tag" \
    https://github.com/rclone/rclone.git "$work/rclone"
(
    cd "$work/rclone"
    git apply --check "$repo/patches/vfs-evict-file.patch"
    git apply "$repo/patches/vfs-evict-file.patch"
    git apply --check "$repo/patches/vfs-pin-file.patch"
    git apply "$repo/patches/vfs-pin-file.patch"
    git apply --check "$repo/patches/vfs-offline.patch"
    git apply "$repo/patches/vfs-offline.patch"
    git apply --check "$repo/patches/protondrive-keep-session.patch"
    git apply "$repo/patches/protondrive-keep-session.patch"
    "$go_cmd" test ./backend/protondrive/
    "$go_cmd" build -trimpath -o "$work/rclone-protondrive" .
)
"$repo/tests/mount-cache.sh" "$work/rclone-protondrive"
"$repo/tests/pin-cache.sh" "$work/rclone-protondrive"
"$repo/tests/offline-cache.sh" "$work/rclone-protondrive"
if [[ "$mode" == --test-only ]]; then
    printf '%s built and passed the mount tests. No binary installed.\n' "$tag"
    exit 0
fi

mkdir -p -- "$target"
candidate=$(mktemp "$target/.rclone-protondrive.XXXXXX")
install -m 0755 "$work/rclone-protondrive" "$candidate"
if [[ -e "$binary" ]]; then
    backup=$(mktemp "$target/.rclone-protondrive.previous.XXXXXX")
    install -m 0755 "$binary" "$backup"
    mv -fT -- "$backup" "$previous"
fi
mv -fT -- "$candidate" "$binary"
printf '%s installed at %s. It takes effect on the next mount.\n' "$tag" "$binary"

#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
upstream=${1:?Pass the path to a disposable rclone checkout}

# Later patches depend on changes from earlier patches.
for patch in vfs-evict-file vfs-pin-file vfs-offline protondrive-keep-session; do
    printf 'Checking %s.patch\n' "$patch"
    git -C "$upstream" apply --check "$repo/patches/$patch.patch"
    git -C "$upstream" apply "$repo/patches/$patch.patch"
done

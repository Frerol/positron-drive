#!/usr/bin/env bash
# Applies the project's patches to a disposable rclone checkout:
#
#   apply-rclone-patches.sh RCLONE_DIR
#
# First the rclone patches, in order, then the patches for two Go modules the
# Proton Drive backend uses. Each module is fetched at the version rclone's
# go.mod pins (the Go command checks it against go.sum), copied to
# RCLONE_DIR/third_party/, patched there and used through a go.mod replace.
# Fails, without building anything, when a patch no longer applies or rclone
# moved to another module version. Uses GO (default "go").
set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'Usage: %s RCLONE_DIR\n' "$0" >&2
    exit 2
fi
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
upstream=$(cd -- "$1" && pwd)
go_cmd=${GO:-go}

# Later patches depend on changes from earlier patches.
for patch in vfs-evict-file vfs-pin-file vfs-offline protondrive-keep-session protondrive-change-notify mount-type; do
    printf 'Checking %s.patch\n' "$patch"
    git -C "$upstream" apply --check "$repo/patches/$patch.patch"
    git -C "$upstream" apply "$repo/patches/$patch.patch"
done

# MODULE VERSION PATCH, in apply order: Proton-API-Bridge has no access to
# Drive events, go-proton-api's drive event paging repeats the same page, and
# neither sends the block verifier Proton requires for uploads. A module is
# copied once; its patches apply in the order listed.
while read -r module version patch; do
    printf 'Checking %s.patch for %s %s\n' "$patch" "$module" "$version"
    actual=$(cd -- "$upstream" && "$go_cmd" list -m -f '{{.Version}}' "$module")
    if [[ "$actual" != "$version" ]]; then
        printf 'rclone uses %s %s, but patches/%s.patch is for %s. Port the patch.\n' \
            "$module" "$actual" "$patch" "$version" >&2
        exit 1
    fi
    source=$(cd -- "$upstream" && "$go_cmd" mod download -json "$module@$version" |
        sed -n 's/^[[:space:]]*"Dir": "\(.*\)",$/\1/p')
    [[ -d "$source" ]] || { printf 'Could not download %s %s.\n' "$module" "$version" >&2; exit 1; }
    target=third_party/${module##*/}
    if [[ ! -d "$upstream/$target" ]]; then
        mkdir -p -- "$upstream/third_party"
        cp -R -- "$source" "$upstream/$target"
        chmod -R u+w -- "$upstream/$target"
        (cd -- "$upstream" && "$go_cmd" mod edit -replace "$module=./$target")
    fi
    git -C "$upstream" apply --check --directory="$target" "$repo/patches/$patch.patch"
    git -C "$upstream" apply --directory="$target" "$repo/patches/$patch.patch"
done <<'MODULES'
github.com/rclone/go-proton-api v1.0.4 go-proton-api-drive-events
github.com/rclone/Proton-API-Bridge v1.0.5 proton-api-bridge-drive-events
github.com/rclone/go-proton-api v1.0.4 go-proton-api-block-verifier
github.com/rclone/Proton-API-Bridge v1.0.5 proton-api-bridge-block-verifier
MODULES

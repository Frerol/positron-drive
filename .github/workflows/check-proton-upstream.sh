#!/usr/bin/env bash
# Fails when Proton changes the SDK README's "Current Status" section (where the
# cryptographic model change is announced) or publishes a Proton Drive CLI newer
# than the one scripts/build-appimage.sh downloads. See docs/roadmap.md item 12.
#
# For a local run without network, set PROTON_SDK_README to a README file and
# PROTON_CLI_TAGS to a file with one tag (cli/vX.Y.Z) per line.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
baseline=$repo/.github/proton/sdk-current-status.md
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failed=0

if [[ -n ${PROTON_SDK_README:-} ]]; then
    cp -- "$PROTON_SDK_README" "$work/README.md"
else
    curl -fsSL https://raw.githubusercontent.com/ProtonDriveApps/sdk/main/README.md -o "$work/README.md"
fi
# The section runs from its heading to the next level-2 heading.
awk '/^## / { inside = ($0 == "## Current Status") } inside' "$work/README.md" > "$work/status.md"
if [[ ! -s $work/status.md ]]; then
    printf 'The SDK README has no "## Current Status" section any more. Read it.\n' >&2
    failed=1
elif ! diff -u "$baseline" "$work/status.md"; then
    printf 'The SDK README'\''s "Current Status" section changed. Read it, record what it says in\n' >&2
    printf 'docs/roadmap.md item 12, then copy the new section to %s.\n' "${baseline#"$repo/"}" >&2
    failed=1
else
    printf 'SDK "Current Status" section unchanged.\n'
fi

pinned=$(sed -n 's|.*proton\.me/download/drive/cli/\([0-9][0-9.]*\)/.*|\1|p' "$repo/scripts/build-appimage.sh" | head -n 1)
if [[ -z $pinned ]]; then
    printf 'Could not find the Proton Drive CLI version in scripts/build-appimage.sh.\n' >&2
    exit 1
fi
if [[ -n ${PROTON_CLI_TAGS:-} ]]; then
    cp -- "$PROTON_CLI_TAGS" "$work/tags"
else
    gh api 'repos/ProtonDriveApps/sdk/git/matching-refs/tags/cli/v' --paginate --jq '.[].ref' \
        | sed 's|^refs/tags/||' > "$work/tags"
fi
latest=$(sed -n 's|^cli/v\([0-9][0-9.]*\)$|\1|p' "$work/tags" | sort -V | tail -n 1)
if [[ -z $latest ]]; then
    printf 'Found no Proton Drive CLI release tags.\n' >&2
    failed=1
elif [[ $(printf '%s\n%s\n' "$pinned" "$latest" | sort -V | tail -n 1) != "$pinned" ]]; then
    printf 'Proton Drive CLI %s is out; the build downloads %s. Read its changelog and\n' "$latest" "$pinned" >&2
    printf 'update the version and checksums in scripts/build-appimage.sh and docs/build.md.\n' >&2
    failed=1
else
    printf 'Proton Drive CLI %s is the latest release.\n' "$pinned"
fi
exit "$failed"

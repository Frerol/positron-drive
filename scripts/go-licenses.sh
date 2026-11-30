#!/usr/bin/env bash
# Copies the licence notices of everything a Go program links: the Go standard
# library and every module it depends on, from the module cache.
#
#   go-licenses.sh SOURCE_DIR PACKAGE DEST_DIR
#
# SOURCE_DIR is the module checkout, PACKAGE the main package (for example "."
# or "./cmd/protondrive"), DEST_DIR where to write. Each module gets
# DEST_DIR/<module path>@<version>/ with its LICENSE, COPYING and NOTICE files;
# the standard library's goes to DEST_DIR/go/. Fails if a module has none, so
# nothing is shipped without its notice. Uses GO (default "go") and the same
# GOOS/GOARCH/CGO_ENABLED environment as the build.
set -euo pipefail

if [[ $# -ne 3 ]]; then
    printf 'Usage: %s SOURCE_DIR PACKAGE DEST_DIR\n' "$0" >&2
    exit 2
fi
source_dir=$1
package=$2
dest=$3
go_cmd=${GO:-go}
mkdir -p -- "$dest/go"

copy_notices() { # copy_notices FROM_DIR TO_DIR: copies the top-level notice files
    local from=$1 to=$2 file found=false
    for file in "$from"/*; do
        [[ -f "$file" ]] || continue
        case "${file##*/}" in
            [Ll][Ii][Cc][Ee][Nn][CcSs][Ee]*|[Cc][Oo][Pp][Yy][Ii][Nn][Gg]*|[Nn][Oo][Tt][Ii][Cc][Ee]*|PATENTS)
                mkdir -p -- "$to"
                install -m 0644 "$file" "$to/"
                found=true
                ;;
        esac
    done
    [[ "$found" == true ]]
}

# Go's own distribution keeps LICENSE in GOROOT; Arch-based packages move it to
# /usr/share/licenses/go.
goroot=$("$go_cmd" env GOROOT)
copy_notices "$goroot" "$dest/go" || copy_notices /usr/share/licenses/go "$dest/go" ||
    { printf 'No licence file for the Go standard library in %s or /usr/share/licenses/go.\n' "$goroot" >&2; exit 1; }

count=0
missing=()
while read -r module dir; do
    [[ -n "$module" ]] || continue
    if [[ -z "$dir" ]] || ! copy_notices "$dir" "$dest/$module"; then
        missing+=("$module")
    fi
    count=$((count + 1))
done < <(cd -- "$source_dir" &&
    "$go_cmd" list -deps -f '{{with .Module}}{{if not .Main}}{{.Path}}@{{.Version}} {{.Dir}}{{end}}{{end}}' "$package" |
    sort -u)

if (( ${#missing[@]} )); then
    printf 'No licence file found for: %s\n' "${missing[@]}" >&2
    exit 1
fi
printf 'Copied the licence notices of %s modules and the Go standard library.\n' "$count"

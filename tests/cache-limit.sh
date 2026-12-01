#!/usr/bin/env bash
# The cache size limit: how it is saved, refused and passed to rclone (mocked).
set -euo pipefail

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
export HOME="$root/home"
export XDG_RUNTIME_DIR="$root/runtime"
export XDG_CONFIG_HOME="$root/config"
export LANG=C LANGUAGE= LC_ALL= LC_MESSAGES=
export TEST_LOG="$root/mount-arguments"
export MOUNTED="$root/mounted"
export PINNED="$root/pinned"
bin="$HOME/.local/share/positron-drive/bin"
mkdir -p "$root/mock" "$bin"
mock="$root/mock/command"

cat > "$mock" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "${0##*/}" in
    findmnt)
        if [[ -f "$MOUNTED" ]]; then printf '%s\n' 'positron-drive:'; else exit 1; fi
        ;;
    rclone-protondrive)
        if [[ "$1" == rc ]]; then
            [[ -f "$MOUNTED" ]] || exit 1
            printf '{"diskCache":{"bytesUsed":%s,"bytesPinned":%s,"uploadsQueued":0}}\n' \
                3000000000 "$(cat "$PINNED")"
        else
            printf '%s\n' "$*" > "$TEST_LOG"
        fi
        ;;
esac
EOF
chmod 0755 "$mock"
ln -s "$mock" "$root/mock/findmnt"
ln -s "$mock" "$bin/rclone-protondrive"
export PATH="$root/mock:$PATH"
printf '%s\n' '[positron-drive]' 'type = protondrive' 'client_uid = u' 'client_access_token = a' \
    'client_refresh_token = r' 'client_salted_key_pass = s' > "$HOME/.local/share/positron-drive/rclone.conf"
control="$project/app/positron-drive-control"
limit_file="$XDG_CONFIG_HOME/positron-drive/cache-limit"
fail() { printf '%s\n' "$1" >&2; exit 1; }

# No limit by default; the disk always keeps 5 GiB free.
test "$("$control" cache)" = 'off - -' || fail 'The default cache state is wrong.'
"$control" serve
grep -Fq -- '--vfs-cache-min-free-space 5G' "$TEST_LOG" || fail 'serve did not keep 5 GiB free.'
grep -Fq -- '--dir-cache-time 40m' "$TEST_LOG" || fail 'serve did not keep listings for 40 min.'
if grep -Fq -- '--vfs-cache-max-size' "$TEST_LOG"; then fail 'serve set a size limit by default.'; fi

# A limit is saved and passed to the next mount.
"$control" set-cache-limit 10
test "$(cat "$limit_file")" = 10 || fail 'The limit was not saved.'
"$control" serve
grep -Fq -- '--vfs-cache-max-size 10G' "$TEST_LOG" || fail 'serve did not pass the limit.'

# Invalid values are refused with the usage exit code and change nothing.
for value in 0 -1 5G abc ''; do
    status=0
    "$control" set-cache-limit "$value" 2>/dev/null || status=$?
    test "$status" = 2 || fail "set-cache-limit '$value' exited with $status instead of 2."
done
test "$(cat "$limit_file")" = 10 || fail 'An invalid value changed the limit.'

# While mounted, the use is reported, a limit below the kept files is refused
# with exit code 4, and a valid one says when it applies.
touch "$MOUNTED"
printf '%s\n' 2000000000 > "$PINNED"
test "$("$control" cache)" = '10 3000000000 2000000000' || fail 'The cache use is not reported.'
status=0
message=$("$control" set-cache-limit 1 2>&1) || status=$?
test "$status" = 4 || fail "A limit below the kept files exited with $status instead of 4."
[[ "$message" == *'Kept files use more space than this limit'* ]] || fail 'The refusal has no explanation.'
test "$(cat "$limit_file")" = 10 || fail 'A refused limit was saved.'
message=$("$control" set-cache-limit 2)
test "$(cat "$limit_file")" = 2 || fail 'A limit above the kept files was not saved.'
[[ "$message" == *'next time the drive is mounted'* ]] || fail 'The change does not say when it applies.'

# Removing the limit deletes the setting.
"$control" set-cache-limit off >/dev/null
test ! -e "$limit_file" || fail 'Turning the limit off kept the setting.'
test "$("$control" cache)" = 'off 3000000000 2000000000' || fail 'The limit is still reported.'
printf '%s\n' 'Cache limit saving, refusal of limits below kept files and mount arguments verified.'

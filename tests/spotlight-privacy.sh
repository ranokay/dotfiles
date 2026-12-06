#!/usr/bin/env bash
# Activation excludes a folder through Spotlight's privacy list, the
# Exclusions array in the data volume's VolumeConfiguration.plist. The plist is
# a JSON fixture here, and plutil, PlistBuddy and killall are stubs that read,
# edit and log against it, so the cases need neither root nor Full Disk Access.
# The stubs take only the commands spotlight.sh sends; anything else fails the
# test.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script=$here/../modules/darwin/spotlight/spotlight.sh
scratch=$(mktemp -d)
trap 'chmod -R u+w "$scratch"; rm -rf "$scratch"' EXIT

JQ=$(command -v jq)
export JQ
export SPOTLIGHT_SETTLE=0
export KILLALL_LOG="$scratch/killall.log"
export SPOTLIGHT_DENY="$scratch/deny"

# No fixture volume holds the folders below, so they classify as folders.
cat >"$scratch/mount" <<'EOF'
/dev/disk3s1 on / (apfs, sealed, local, read-only, journaled)
EOF
export SPOTLIGHT_MOUNT="$scratch/mount"

mkdir "$scratch/bin"
cat >"$scratch/bin/plutil" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ "$*" = "-extract Exclusions json -o - $SPOTLIGHT_PLIST" ] || {
  printf 'plutil stub: unexpected arguments: %s\n' "$*" >&2
  exit 64
}
if [ -e "$SPOTLIGHT_DENY" ]; then
  printf '%s: Operation not permitted\n' "$SPOTLIGHT_PLIST" >&2
  exit 1
fi
jq -ce '.Exclusions // error("No value at that key path or invalid key path: Exclusions")' "$SPOTLIGHT_PLIST"
EOF
cat >"$scratch/bin/PlistBuddy" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ $# = 3 ] && [ "$1" = -c ] && [ "$3" = "$SPOTLIGHT_PLIST" ] || {
  printf 'PlistBuddy stub: unexpected arguments: %s\n' "$*" >&2
  exit 64
}
if [ -e "$SPOTLIGHT_DENY" ]; then
  printf 'Error Reading File: %s\n' "$SPOTLIGHT_PLIST" >&2
  exit 1
fi
edit() {
  jq "$@" "$SPOTLIGHT_PLIST" >"$SPOTLIGHT_PLIST.new"
  mv "$SPOTLIGHT_PLIST.new" "$SPOTLIGHT_PLIST"
}
case $2 in
  "Add :Exclusions array")
    if jq -e 'has("Exclusions")' "$SPOTLIGHT_PLIST" >/dev/null; then
      printf 'Add: ":Exclusions" Entry Already Exists\n' >&2
      exit 1
    fi
    edit '.Exclusions = []'
    ;;
  "Add :Exclusions: string "*)
    if [ -n "${PLISTBUDDY_DENY_WRITE:-}" ]; then
      printf 'Error Writing File: %s\n' "$SPOTLIGHT_PLIST" >&2
      exit 1
    fi
    # Reports success without writing, as a save mds overwrote would.
    [ -n "${PLISTBUDDY_DROP_WRITE:-}" ] && exit 0
    edit --arg path "${2#"Add :Exclusions: string "}" '.Exclusions += [$path]'
    ;;
  *)
    printf 'PlistBuddy stub: unexpected command: %s\n' "$2" >&2
    exit 64
    ;;
esac
EOF
cat >"$scratch/bin/killall" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$KILLALL_LOG"
EOF
chmod +x "$scratch/bin/"*
export PLUTIL="$scratch/bin/plutil"
export PLISTBUDDY="$scratch/bin/PlistBuddy"
export KILLALL="$scratch/bin/killall"

developer=$scratch/Developer
mkdir "$developer"
other=$scratch/Other
mkdir "$other"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

# Each case starts from its own plist, status file and empty killall log.
setup() { # name plist-json
  export SPOTLIGHT_PLIST="$scratch/$1.plist"
  status=$scratch/$1.json
  printf '%s\n' "$2" >"$SPOTLIGHT_PLIST"
  : >"$KILLALL_LOG"
  rm -f "$SPOTLIGHT_DENY"
}

run() { # name path...
  local name=$1
  shift
  if ! bash "$script" gen-current "$status" "$@" 2>"$scratch/stderr"; then
    cat "$scratch/stderr" >&2
    fail "$name" "spotlight.sh exited non-zero"
  fi
}

field() { # path field
  jq -r --arg path "$1" ".paths[\$path].$2" "$status"
}

expect_state() { # name path state detail
  local name=$1 path=$2
  [ "$(field "$path" state)" = "$3" ] || fail "$name" "state [$(field "$path" state)], want [$3]"
  [ "$(field "$path" detail)" = "$4" ] || fail "$name" "detail [$(field "$path" detail)], want [$4]"
}

expect_list() { # name json
  local got
  got=$(jq -c '.Exclusions' "$SPOTLIGHT_PLIST")
  [ "$got" = "$2" ] || fail "$1" "Exclusions $got, want $2"
}

expect_restart() { # name yes|no
  case $2 in
    yes) [ "$(cat "$KILLALL_LOG")" = mds ] || fail "$1" "mds not restarted once: [$(<"$KILLALL_LOG")]" ;;
    no) [ ! -s "$KILLALL_LOG" ] || fail "$1" "mds restarted: [$(<"$KILLALL_LOG")]" ;;
  esac
}

name="creates Exclusions"
setup create '{}'
run "$name" "$developer"
expect_state "$name" "$developer" applied "Spotlight privacy list"
expect_list "$name" "$(jq -cn --arg d "$developer" '[$d]')"
expect_restart "$name" yes
printf 'ok %s\n' "$name"

# The same plist and status again: already listed, so nothing changes.
name="no duplicate on a second run"
: >"$KILLALL_LOG"
run "$name" "$developer"
expect_state "$name" "$developer" applied "Spotlight privacy list"
expect_list "$name" "$(jq -cn --arg d "$developer" '[$d]')"
expect_restart "$name" no
printf 'ok %s\n' "$name"

name="adds to an existing list"
setup add "$(jq -cn --arg o "$other" '{Exclusions: [$o]}')"
run "$name" "$developer"
expect_state "$name" "$developer" applied "Spotlight privacy list"
expect_list "$name" "$(jq -cn --arg o "$other" --arg d "$developer" '[$o, $d]')"
expect_restart "$name" yes
printf 'ok %s\n' "$name"

name="missing path"
setup missing '{"Exclusions": []}'
run "$name" "$scratch/absent" "$developer"
expect_state "$name" "$scratch/absent" not-present "does not exist; nothing to exclude"
expect_state "$name" "$developer" applied "Spotlight privacy list"
expect_list "$name" "$(jq -cn --arg d "$developer" '[$d]')"
[ ! -e "$scratch/absent" ] || fail "$name" "activation created the path"
printf 'ok %s\n' "$name"

name="missing path alone"
setup missing-alone '{"Exclusions": []}'
run "$name" "$scratch/absent"
expect_state "$name" "$scratch/absent" not-present "does not exist; nothing to exclude"
expect_list "$name" '[]'
expect_restart "$name" no
printf 'ok %s\n' "$name"

name="read failure"
setup read-failure '{"Exclusions": []}'
touch "$SPOTLIGHT_DENY"
run "$name" "$developer"
expect_state "$name" "$developer" failed \
  "cannot add Exclusions to $SPOTLIGHT_PLIST: Error Reading File: $SPOTLIGHT_PLIST"
rm -f "$SPOTLIGHT_DENY"
expect_list "$name" '[]'
expect_restart "$name" no
printf 'ok %s\n' "$name"

name="write failure"
setup write-failure '{"Exclusions": []}'
PLISTBUDDY_DENY_WRITE=1 run "$name" "$developer"
expect_state "$name" "$developer" failed \
  "cannot add $developer to $SPOTLIGHT_PLIST: Error Writing File: $SPOTLIGHT_PLIST"
expect_list "$name" '[]'
expect_restart "$name" no
printf 'ok %s\n' "$name"

# The write reports success but the read-back does not show the path.
name="read-back mismatch"
setup read-back '{"Exclusions": []}'
PLISTBUDDY_DROP_WRITE=1 run "$name" "$developer"
expect_state "$name" "$developer" failed "not in the Spotlight privacy list after adding it"
expect_restart "$name" yes
printf 'ok %s\n' "$name"

name="no plist"
setup no-plist '{}'
rm "$SPOTLIGHT_PLIST"
run "$name" "$developer"
expect_state "$name" "$developer" failed "no $SPOTLIGHT_PLIST"
expect_restart "$name" no
printf 'ok %s\n' "$name"

# A status directory that cannot be created: activation still succeeds, warns,
# and leaves no temporary file behind. The directory is missing on purpose:
# activation's `install -d -m 0755` would make an existing one writable again.
name="status write failure"
setup status-write '{"Exclusions": []}'
mkdir "$scratch/locked"
chmod 0555 "$scratch/locked"
status=$scratch/locked/status/status.json
run "$name" "$developer"
if [ "$(id -u)" != 0 ]; then
  grep -qF "warning: cannot write $status" "$scratch/stderr" ||
    fail "$name" "no warning: [$(<"$scratch/stderr")]"
fi
leftover=$(find "$scratch/locked" -name 'spotlight.*')
[ -z "$leftover" ] || fail "$name" "temporary file left: $leftover"
printf 'ok %s\n' "$name"

printf 'ok spotlight privacy list\n'

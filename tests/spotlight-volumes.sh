#!/usr/bin/env bash
# Activation classifies a volume from its mount options. A nobrowse volume
# with no Spotlight store is recorded applied without an mdutil call; a
# nobrowse volume with a store, and a browsable volume, take the mdutil path.
# The mount table and mdutil are fixtures, so the cases need neither root nor a
# real volume; the mount points are directories, as real ones are.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script=$here/../modules/darwin/spotlight/spotlight.sh
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

JQ=$(command -v jq)
export JQ
export MDUTIL_LOG="$scratch/mdutil.log"

cat >"$scratch/mount" <<EOF
/dev/disk3s1 on / (apfs, sealed, local, read-only, journaled)
/dev/disk3s5 on /System/Volumes/Data (apfs, local, journaled)
/dev/disk4s7 on /nix (apfs, local, nosuid, journaled, noatime, nobrowse, protect)
/dev/disk5s1 on $scratch/nobrowse-with-store (apfs, local, nosuid, journaled, noatime, nobrowse, protect)
/dev/disk5s2 on $scratch/browsable (apfs, local, journaled)
EOF
export SPOTLIGHT_MOUNT="$scratch/mount"

cat >"$scratch/mdutil" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$MDUTIL_LOG"
case "$1" in
  -s) printf 'Indexing disabled.\n' ;;
esac
EOF
chmod +x "$scratch/mdutil"
export MDUTIL="$scratch/mdutil"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

run() { # path status
  local path=$1 status=$2
  : >"$MDUTIL_LOG"
  if ! bash "$script" gen-current "$status" "$path" 2>"$scratch/stderr"; then
    cat "$scratch/stderr" >&2
    fail "$path" "spotlight.sh exited non-zero"
  fi
}

field() { # path status field
  local path=$1 status=$2 field=$3
  jq -r --arg path "$path" ".paths[\$path].${field}" "$status"
}

expect_mdutil() { # name path status
  local name=$1 path=$2 status=$3
  [ "$(field "$path" "$status" state)" = applied ] || fail "$name" "state [$(field "$path" "$status" state)], want [applied]"
  [ "$(field "$path" "$status" detail)" = "mdutil -s: indexing disabled" ] ||
    fail "$name" "detail [$(field "$path" "$status" detail)]"
  grep -qxF -- "-i off $path" "$MDUTIL_LOG" ||
    fail "$name" "mdutil -i off did not run: [$(<"$MDUTIL_LOG")]"
  grep -qxF -- "-s $path" "$MDUTIL_LOG" ||
    fail "$name" "mdutil -s did not run: [$(<"$MDUTIL_LOG")]"
}

# A nobrowse volume with no store is applied, and mdutil is never called. The
# store override keeps the real /nix store out of the check.
export SPOTLIGHT_STORE_DIR="$scratch/absent"
status=$scratch/nobrowse-no-store.json
run /nix "$status"
[ "$(field /nix "$status" state)" = applied ] || fail "nobrowse without store" "state [$(field /nix "$status" state)], want [applied]"
[ "$(field /nix "$status" detail)" = "nobrowse mount, no Spotlight store" ] ||
  fail "nobrowse without store" "detail [$(field /nix "$status" detail)]"
[ ! -s "$MDUTIL_LOG" ] || fail "nobrowse without store" "mdutil ran: [$(<"$MDUTIL_LOG")]"
printf 'ok nobrowse without store\n'

# A nobrowse volume with a store keeps the mdutil path. No store override: the
# fixture volume carries a real .Spotlight-V100, so the default check runs.
unset SPOTLIGHT_STORE_DIR
mkdir -p "$scratch/nobrowse-with-store/.Spotlight-V100"
status=$scratch/nobrowse-with-store.json
run "$scratch/nobrowse-with-store" "$status"
expect_mdutil "nobrowse with store" "$scratch/nobrowse-with-store" "$status"
printf 'ok nobrowse with store\n'

# A browsable volume keeps the mdutil path.
mkdir -p "$scratch/browsable"
status=$scratch/browsable.json
run "$scratch/browsable" "$status"
expect_mdutil "browsable volume" "$scratch/browsable" "$status"
printf 'ok browsable volume\n'

printf 'ok spotlight volumes\n'

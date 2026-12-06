#!/usr/bin/env bash
# mac clean hands ADR 0015's retention to nh: the newest 10 generations and
# everything younger than 30 days stay, read from the generated expectations.
# A stub nh records every call, so the arguments are checked without touching
# a real profile. A dry run never needs root; the real run cleans every
# profile. An nh failure is an error (2).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task="$here/../mise-tasks/mac/clean"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

: "${MAC_EXPECTED:?set MAC_EXPECTED to the generated expected.json}"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

keep=$(jq -r '.budgets.keepGenerations' "$MAC_EXPECTED")
age=$(jq -r '.budgets.generationAgeDays' "$MAC_EXPECTED")
[ "$keep" = 10 ] || fail "expectations" "keepGenerations $keep, want ADR 0015's 10"
[ "$age" = 30 ] || fail "expectations" "generationAgeDays $age, want ADR 0015's 30"

cat >"$scratch/nh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$scratch/nh.log"
[ -z "\${NH_FAIL:-}" ] || exit 1
EOF
chmod +x "$scratch/nh"

profile=$scratch/profiles/system

run() { # name want-exit env...
  local name=$1 want=$2 status=0
  shift 2
  : >"$scratch/nh.log"
  env MAC_NH="$scratch/nh" MAC_SYSTEM_PROFILE="$profile" MAC_EXPECTED="$MAC_EXPECTED" "$@" \
    bash "$task" >"$scratch/out" 2>&1 || status=$?
  [ "$status" -eq "$want" ] || fail "$name" "exit $status, want $want: $(cat "$scratch/out")"
}

expect_calls() { # name want-log
  local got
  got=$(cat "$scratch/nh.log")
  [ "$got" = "$2" ] || fail "$1" "nh calls:
$got
want:
$2"
}

name="dry run needs no root"
run "$name" 0 usage_generations=true usage_dry_run=true
expect_calls "$name" "clean profile $profile --dry --no-gc --keep 10 --keep-since 30d
clean user --dry --no-gc --keep-one --keep 10 --keep-since 30d"
grep -q '^dry run: nothing deleted' "$scratch/out" || fail "$name" "no dry-run line: $(cat "$scratch/out")"
printf 'ok %s\n' "$name"

name="real run cleans every profile"
run "$name" 0 usage_generations=true
expect_calls "$name" "clean all --keep-one --keep 10 --keep-since 30d"
printf 'ok %s\n' "$name"

# Plain `mac clean` cleans Homebrew's cache first, then the generations.
name="plain clean includes generations"
run "$name" 0 usage_dry_run=true
expect_calls "$name" "clean profile $profile --dry --no-gc --keep 10 --keep-since 30d
clean user --dry --no-gc --keep-one --keep 10 --keep-since 30d"
printf 'ok %s\n' "$name"

name="nh failure is an error"
run "$name" 2 usage_generations=true NH_FAIL=1
printf 'ok %s\n' "$name"

printf 'ok generations\n'

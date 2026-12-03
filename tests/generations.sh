#!/usr/bin/env bash
# Retention selection tests. Fake profiles with only a number and an age,
# so the newest-10, max-age and active-generation rules are checked without
# touching real generation links.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task="$here/../mise-tasks/mac/clean"
fixture=$(mktemp)
trap 'rm -f "$fixture"' EXIT

: "${MAC_EXPECTED:?set MAC_EXPECTED to the generated expected.json}"

run() { # name rows active-system active-hm expected-deletions
  local name=$1 data=$2 active_sys=$3 active_hm=$4 want=$5
  local out got
  printf '%s\n' "$data" >"$fixture"
  out=$(MAC_GENERATIONS_FILE="$fixture" \
    MAC_ACTIVE_SYSTEM="$active_sys" MAC_ACTIVE_HM="$active_hm" \
    usage_generations=true usage_dry_run=true \
    bash "$task" 2>&1) || {
    printf 'FAIL %s: task failed\n%s\n' "$name" "$out" >&2
    return 1
  }
  got=$(printf '%s\n' "$out" | awk '/^would delete/ { print $3 ":" $5 }' | sort | paste -sd ' ' -)
  if [ "$got" != "$want" ]; then
    printf 'FAIL %s: deleted [%s], want [%s]\n%s\n' "$name" "$got" "$want" "$out" >&2
    return 1
  fi
  printf 'ok %s\n' "$name"
}

gen_rows() { # profile start end age
  local profile=$1 first=$2 last=$3 age=$4 n
  for n in $(seq "$first" "$last"); do
    printf '%s\t%s\t%s\n' "$profile" "$n" "$age"
  done
}

# Twelve all-old generations: only the two outside the newest ten go.
run "newest 10 kept" "$(gen_rows system 1 12 100)" 12 0 "system:1 system:2"

# Exactly ten old generations: the newest-10 rule protects them all.
run "ten old kept" "$(gen_rows system 1 10 100)" 10 0 ""

# Twelve generations, only the two oldest beyond the window.
two_old=$(
  gen_rows system 1 2 40
  gen_rows system 3 12 1
)
run "two oldest beyond 30 days" "$two_old" 12 0 "system:1 system:2"

# A young generation outside the newest ten is kept by age.
young_outside=$(
  printf 'system\t1\t40\n'
  printf 'system\t2\t5\n'
  gen_rows system 3 12 40
)
run "young outside newest 10 kept" "$young_outside" 12 0 "system:1"

# After mac rollback the active generation can be old and outside the ten.
run "active system generation kept" "$(gen_rows system 1 12 100)" 1 0 "system:2"

# The same rules apply to the Home Manager profile.
run "active home-manager generation kept" "$(gen_rows home-manager 1 12 100)" 0 1 "home-manager:2"

# Numbers can have gaps; the newest ten are ranked, not assumed contiguous.
gapped=$(
  printf 'system\t1\t100\n'
  gen_rows system 2 9 100
  printf 'system\t11\t100\n'
  printf 'system\t20\t100\n'
)
run "gapped numbers keep the newest 10" "$gapped" 20 0 "system:1"
run "gapped active old generation kept" "$gapped" 1 0 ""

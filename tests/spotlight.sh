#!/usr/bin/env bash
# The Spotlight doctor row reads the status activation wrote. These fixtures
# drive both the helper and the doctor task itself: missing, stale, on, off,
# failed, malformed, and a path the status does not mention.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

export MAC_EXPECTED="$scratch/expected.json"
export MAC_SYSTEM_GENERATION=gen-current
export MAC_SPOTLIGHT_STATUS="$scratch/spotlight.json"

jq -n --arg status "$MAC_SPOTLIGHT_STATUS" '{
  version: 1,
  defaults: [],
  casks: [],
  launchd: [],
  manualBinaries: [],
  spotlight: ["/nix", "/Users/fixture/Developer"],
  spotlightStatus: $status,
  path: {allowed: [], nixDirs: [], nixPrefixes: []},
  budgets: {
    zshStartupMs: 1,
    maxGenerations: 1,
    keepGenerations: 1,
    generationAgeDays: 1,
    installerAgeDays: 1
  },
  nix: {determinateVersion: "0.0.0"}
}' >"$MAC_EXPECTED"

# shellcheck disable=SC1091
. "$here/../mise-tasks/mac/_lib"
# spotlight_check assigns these; doctor and the fixture read them.
spotlight_state=warn
spotlight_detail=

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

status_fixture() { # generation nix-state developer-state
  jq -n --arg generation "$1" --arg nix "$2" --arg developer "$3" '
    {version: 1, generation: $generation, writtenAt: "2026-12-04T00:00:00Z",
     paths: {
       "/nix": {state: $nix, detail: "fixture"},
       "/Users/fixture/Developer": {state: $developer, detail: "fixture"}
     }}' >"$MAC_SPOTLIGHT_STATUS"
}

expect() { # name want pattern
  local name=$1 want=$2 pattern=$3
  spotlight_check
  [ "$spotlight_state" = "$want" ] || fail "$name helper" "state [$spotlight_state], want [$want]"
  case "$spotlight_detail" in
    *"$pattern"*) ;;
    *) fail "$name helper" "detail [$spotlight_detail] lacks [$pattern]" ;;
  esac
  doctor_row "$name" "$want" "$pattern"
  printf 'ok %s\n' "$name"
}

doctor_row() { # name want pattern
  local name=$1 want=$2 pattern=$3 out code=0 state detail
  out=$(usage_json=true MAC_FIXTURE=1 MAC_FIXTURE_ONLY=spotlight MAC_EXPECTED="$MAC_EXPECTED" \
    MAC_SPOTLIGHT_STATUS="$MAC_SPOTLIGHT_STATUS" MAC_SYSTEM_GENERATION=gen-current \
    bash "$here/../mise-tasks/mac/doctor") || code=$?
  state=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "spotlight") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "spotlight") | .detail')
  [ "$state" = "$want" ] || fail "$name doctor" "state [$state], want [$want] ($out)"
  case "$detail" in
    *"$pattern"*) ;;
    *) fail "$name doctor" "detail [$detail] lacks [$pattern]" ;;
  esac
  if [ "$want" = ok ]; then
    [ "$code" -eq 0 ] || fail "$name doctor" "exit $code, want 0"
  else
    [ "$code" -eq 1 ] || fail "$name doctor" "exit $code, want 1"
  fi
}

rm -f "$MAC_SPOTLIGHT_STATUS"
expect "missing status" warn "no Spotlight status"

status_fixture gen-old off off
expect "stale generation" warn "not the running"

status_fixture gen-current on off
expect "indexing on" warn "/nix=on"

status_fixture gen-current failed off
expect "activation failed" warn "/nix=failed"

status_fixture gen-current off off
expect "indexing off" ok "indexing off"

printf 'not json\n' >"$MAC_SPOTLIGHT_STATUS"
expect "malformed status" warn "unreadable"

status_fixture gen-current off off
jq 'del(.paths["/nix"])' "$MAC_SPOTLIGHT_STATUS" >"$scratch/trimmed.json"
mv "$scratch/trimmed.json" "$MAC_SPOTLIGHT_STATUS"
expect "path missing from status" warn "/nix=missing"

printf 'ok spotlight\n'

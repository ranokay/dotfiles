#!/usr/bin/env bash
# The Spotlight doctor row reads the status activation wrote. These fixtures
# drive the same helper doctor calls: missing, stale, on, off, failed,
# malformed, and a path the status does not mention.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

export MAC_EXPECTED="$scratch/expected.json"
export MAC_SYSTEM_GENERATION=gen-current
export MAC_SPOTLIGHT_STATUS="$scratch/spotlight.json"

jq -n '{spotlight:["/nix","/Users/ranokay/Developer"]}' >"$MAC_EXPECTED"

# shellcheck disable=SC1091
. "$here/../mise-tasks/mac/_lib"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

status_fixture() { # generation nix-state developer-state
  jq -n --arg generation "$1" --arg nix "$2" --arg developer "$3" '
    {version: 1, generation: $generation, writtenAt: "2026-12-04T00:00:00Z",
     paths: {
       "/nix": {state: $nix, detail: "fixture"},
       "/Users/ranokay/Developer": {state: $developer, detail: "fixture"}
     }}' >"$MAC_SPOTLIGHT_STATUS"
}

expect() { # name want pattern
  local name=$1 want=$2 pattern=$3 out verdict detail
  out=$(spotlight_verdict)
  IFS=$'\t' read -r verdict detail <<<"$out"
  [ "$verdict" = "$want" ] || fail "$name" "verdict [$verdict], want [$want] ($out)"
  case "$detail" in
    *"$pattern"*) ;;
    *) fail "$name" "detail [$detail] lacks [$pattern]" ;;
  esac
  printf 'ok %s\n' "$name"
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

#!/usr/bin/env bash
# The Spotlight doctor row reads the status activation wrote. These fixtures
# drive both the helper and the doctor task itself: missing, stale, applied,
# failed, not-present, a version 1 or 3 file, a non-object entry, malformed,
# a path the status does not mention, the expected.json status path, an
# empty path list, and an empty status path.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d)
declared_status_path="$scratch/status.json"
trap 'rm -rf "$scratch"' EXIT

export MAC_EXPECTED="$scratch/expected.json"
export MAC_SYSTEM_GENERATION=gen-current
export MAC_SPOTLIGHT_STATUS="$scratch/spotlight.json"

# Every field check_expected requires, so the file passes its schema. Each run
# selects spotlight alone, so the empty signing values never reach a check;
# tests/doctor-signing.sh drives that row and the missing-field error.
jq -n --arg status "$declared_status_path" --arg dump "$scratch/login-items.txt" '{
  version: 1,
  defaults: [],
  casks: [],
  homebrew: {setupScript: "", masApps: {}},
  launchd: [],
  manualBinaries: [],
  manualApps: [],
  spotlight: ["/nix", "/Users/fixture/Developer"],
  spotlightStatus: $status,
  loginItemsDump: $dump,
  power: {battery: {}, ac: {}},
  xcode: "/nonexistent/Xcode.app",
  path: {allowed: [], nixDirs: [], nixPrefixes: []},
  budgets: {
    zshStartupMs: 1,
    maxGenerations: 1,
    keepGenerations: 1,
    generationAgeDays: 1,
    installerAgeDays: 1
  },
  nix: {determinateVersion: "0.0.0"},
  signing: {publicKey: "", socket: "", keychainItem: ""},
  # Present only so check_expected accepts the file; tests/doctor-agents.sh
  # checks the generated lists.
  mcpServers: [],
  mcpSecretFiles: []
}' >"$MAC_EXPECTED"

# shellcheck disable=SC1091
. "$here/../mise-tasks/mac/_lib"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

status_fixture() { # file generation nix-state developer-state
  local file=$1 generation=$2 nix=$3 developer=$4
  jq -n --arg generation "$generation" --arg nix "$nix" --arg developer "$developer" '
    {version: 2, generation: $generation, writtenAt: "2026-12-04T00:00:00Z",
     paths: {
       "/nix": {state: $nix, detail: "fixture"},
       "/Users/fixture/Developer": {state: $developer, detail: "fixture"}
     }}' >"$file"
}

# shellcheck disable=SC2154 # spotlight_check assigns these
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
  local args=(
    usage_json=true
    MAC_FIXTURE=1
    MAC_FIXTURE_ONLY=spotlight
    MAC_EXPECTED="$MAC_EXPECTED"
    MAC_SYSTEM_GENERATION=gen-current
  )
  if [ -n "${MAC_SPOTLIGHT_STATUS:-}" ]; then
    args+=(MAC_SPOTLIGHT_STATUS="$MAC_SPOTLIGHT_STATUS")
  fi
  out=$(env "${args[@]}" bash "$here/../mise-tasks/mac/doctor") || code=$?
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

status_fixture "$MAC_SPOTLIGHT_STATUS" gen-old applied applied
expect "stale generation" warn "not the running"

status_fixture "$MAC_SPOTLIGHT_STATUS" gen-current failed applied
expect "activation failed" warn "/nix=failed"

status_fixture "$MAC_SPOTLIGHT_STATUS" gen-current applied not-present
expect "path not present" warn "/Users/fixture/Developer=not-present (fixture) (create it, or remove it from vars.spotlightPaths)"

status_fixture "$MAC_SPOTLIGHT_STATUS" gen-current applied applied
jq '.version = 1' "$MAC_SPOTLIGHT_STATUS" >"$scratch/v1.json"
mv "$scratch/v1.json" "$MAC_SPOTLIGHT_STATUS"
expect "version 1 status" warn "stale (format 1)"

status_fixture "$MAC_SPOTLIGHT_STATUS" gen-current applied applied
jq '.version = 3' "$MAC_SPOTLIGHT_STATUS" >"$scratch/v3.json"
mv "$scratch/v3.json" "$MAC_SPOTLIGHT_STATUS"
expect "version 3 status" warn "format 3, newer than this doctor reads (2); update the checkout"

# A broken entry makes the file unreadable, not the path missing.
status_fixture "$MAC_SPOTLIGHT_STATUS" gen-current applied applied
jq '.paths["/nix"] = "applied"' "$MAC_SPOTLIGHT_STATUS" >"$scratch/entry.json"
mv "$scratch/entry.json" "$MAC_SPOTLIGHT_STATUS"
expect "non-object entry" warn "is unreadable"

status_fixture "$MAC_SPOTLIGHT_STATUS" gen-current applied applied
expect "applied" ok "verified at last activation (generation gen-current)"

# The table paints the header and state only when color is forced, and pads
# before painting, so without the escapes it is the plain table byte for byte.
table() { # env arguments
  env -u usage_json "$@" MAC_FIXTURE=1 MAC_FIXTURE_ONLY=spotlight MAC_EXPECTED="$MAC_EXPECTED" \
    MAC_SYSTEM_GENERATION=gen-current MAC_SPOTLIGHT_STATUS="$MAC_SPOTLIGHT_STATUS" \
    bash "$here/../mise-tasks/mac/doctor"
}
esc=$'\033'
plain=$(table NO_COLOR=1)
painted=$(table -u NO_COLOR CLICOLOR_FORCE=1)
[[ $plain != *"$esc"* ]] || fail "table" "escape codes with NO_COLOR"
[[ $painted == *"${esc}[1mcheck"* && $painted == *"${esc}[32mok     ${esc}[0m"* ]] ||
  fail "table" "no painted header or state: $painted"
# paint emits only SGR codes (ESC[<n>m), so stripping those is enough.
# shellcheck disable=SC2001 # the codes vary; a bash pattern cannot repeat a digit
[ "$(sed "s/${esc}\[[0-9]*m//g" <<<"$painted")" = "$plain" ] ||
  fail "table" "the painted table is not the plain one once unpainted"
printf 'ok painted table\n'

# The status path is normally read from expected.json, not the fixture
# override; this case proves doctor reads the declared path.
status_fixture "$declared_status_path" gen-current applied applied
unset MAC_SPOTLIGHT_STATUS
expect "expected status path" ok "indexing off"
export MAC_SPOTLIGHT_STATUS="$scratch/spotlight.json"

printf 'not json\n' >"$MAC_SPOTLIGHT_STATUS"
expect "malformed status" warn "unreadable"

status_fixture "$MAC_SPOTLIGHT_STATUS" gen-current applied applied
jq 'del(.paths["/nix"])' "$MAC_SPOTLIGHT_STATUS" >"$scratch/trimmed.json"
mv "$scratch/trimmed.json" "$MAC_SPOTLIGHT_STATUS"
expect "path missing from status" warn "/nix=missing"

cp "$MAC_EXPECTED" "$scratch/full-expected.json"
jq '.spotlight = []' "$MAC_EXPECTED" >"$scratch/empty.json"
mv "$scratch/empty.json" "$MAC_EXPECTED"
expect "no spotlight paths" warn "no Spotlight paths"

cp "$scratch/full-expected.json" "$MAC_EXPECTED"
jq '.spotlightStatus = ""' "$MAC_EXPECTED" >"$scratch/no-status-path.json"
mv "$scratch/no-status-path.json" "$MAC_EXPECTED"
unset MAC_SPOTLIGHT_STATUS
expect "empty status path" warn "no Spotlight status path"

printf 'ok spotlight\n'

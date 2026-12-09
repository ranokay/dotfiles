#!/usr/bin/env bash
# The doctor agents row: every MCP secret file the configuration names must
# exist and be private, and no agent's own config declares a shared MCP
# server again. Doctor never reads a secret file, only its mode. The
# generated expectations supply the real lists; the test points the secret
# file at $work.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
jq -e '.mcpSecretFiles | type == "array" and length > 0' "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "fixture" "expected.json names no MCP secret file; mcp.nix reads the Context7 key from one"
jq -e '.mcpServers | index("context7") and index("cua-driver")' "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "fixture" "expected.json does not list the shared MCP servers"

key=$work/mcp/context7.key
expected=$work/expected.json
jq --arg key "$key" '.mcpSecretFiles = [$key]' "$MAC_GENERATED_EXPECTED" >"$expected"
mkdir -p "$work/home"

row() { # name want-status want-detail-pattern
  local out code=0 status detail
  out=$(env HOME="$work/home" MAC_NO_PROFILE_PATH=1 usage_json=true MAC_FIXTURE=1 \
    MAC_FIXTURE_ONLY=agents MAC_EXPECTED="$expected" bash "$here/../mise-tasks/mac/doctor") || code=$?
  [ "$code" -le 1 ] || fail "$1" "doctor exit $code: $out"
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "agents") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "agents") | .detail')
  [ "$status" = "$2" ] || fail "$1" "status $status, want $2: $detail"
  grep -q -- "$3" <<<"$detail" || fail "$1" "detail [$detail] lacks [$3]"
  printf 'ok %s\n' "$1"
}

row "missing key" warn "context7.key is missing"
mkdir -p "$work/mcp"
printf 'secret\n' >"$key"
chmod 644 "$key"
row "readable by others" warn "readable beyond its owner"
chmod 600 "$key"
row "private key" ok "secret files are private"

# Claude Code's user scope repeats two shared servers; a server of its own
# (playwright) is not a finding.
printf '%s\n' '{"mcpServers":{"context7":{"type":"http"},"cua-driver":{},"playwright":{}}}' >"$work/home/.claude.json"
row "claude user scope repeats" warn "user scope declares context7 cua-driver again"
printf '%s\n' '{"mcpServers":{"playwright":{}}}' >"$work/home/.claude.json"
mkdir -p "$work/home/.config/opencode"
printf '%s\n' '{"mcp":{"context7":{"type":"remote"}},"theme":"x"}' >"$work/home/.config/opencode/opencode.json"
row "opencode repeats" warn "opencode.json declares context7 again"
printf 'not json' >"$work/home/.config/opencode/opencode.json"
row "opencode unreadable" warn "opencode.json is not JSON"
printf '%s\n' '{"mcp":{}}' >"$work/home/.config/opencode/opencode.json"
row "declared once" ok "MCP servers are declared once"

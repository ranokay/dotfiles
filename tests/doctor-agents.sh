#!/usr/bin/env bash
# The doctor agents row: every MCP secret file the configuration names must
# be a private regular file, and no agent's own config declares a shared MCP
# server again. Doctor never reads a secret file, only its mode. The
# generated expectations supply the server names; the test replaces the
# secret files with two under $work, so the loop over several is covered.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'chmod -R u+rwx "$work" 2>/dev/null; rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
jq -e '.mcpSecretFiles | type == "array" and length > 0 and all(startswith("/"))' \
  "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "fixture" "expected.json names no MCP secret file by absolute path; mcp.nix reads the Context7 key from one"
# Only env file refs are secret files: the Context7 key is one, and REA's
# GHIDRA_INSTALL_DIR, a plain store path, is not.
jq -e '.mcpSecretFiles | any(endswith("/.config/mcp/context7.key")) and all(startswith("/nix/store/") | not)' \
  "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "fixture" "expected.json's mcpSecretFiles are not exactly the env file refs"
jq -e '.mcpServers | type == "array" and length >= 2' "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "fixture" "expected.json lists fewer than two shared MCP servers"
# Sorted, as doctor's `keys[]` names them.
first=$(jq -r '.mcpServers | sort | .[0]' "$MAC_GENERATED_EXPECTED")
second=$(jq -r '.mcpServers | sort | .[1]' "$MAC_GENERATED_EXPECTED")

keys=$work/mcp
a=$keys/a.key
b=$keys/b.key
expected=$work/expected.json
jq --arg a "$a" --arg b "$b" '.mcpSecretFiles = [$a, $b]' "$MAC_GENERATED_EXPECTED" >"$expected"
mkdir -p "$work/home/.config/opencode"
claude=$work/home/.claude.json
opencode=$work/home/.config/opencode/opencode.json

# Exactly 0 for ok and 1 otherwise: only the agents row runs, and a doctor
# that dies (exit 2) must fail the row, not pass it.
row() { # name want-status want-detail-pattern [absent-pattern]
  local out code=0 status detail want=1
  [ "$2" != ok ] || want=0
  out=$(env HOME="$work/home" MAC_NO_PROFILE_PATH=1 usage_json=true MAC_FIXTURE=1 \
    MAC_FIXTURE_ONLY=agents MAC_EXPECTED="$expected" bash "$here/../mise-tasks/mac/doctor") || code=$?
  [ "$code" = "$want" ] || fail "$1" "doctor exit $code, want $want: $out"
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "agents") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "agents") | .detail')
  [ "$status" = "$2" ] || fail "$1" "status $status, want $2: $detail"
  grep -q -- "$3" <<<"$detail" || fail "$1" "detail [$detail] lacks [$3]"
  if [ -n "${4:-}" ] && grep -q -- "$4" <<<"$detail"; then
    fail "$1" "detail [$detail] has [$4]"
  fi
  printf 'ok %s\n' "$1"
}

row "missing keys" warn "a.key is missing.*b.key is missing"
jq '.mcpSecretFiles += ["", "relative.key"]' "$expected" >"$work/with-odd.json"
mv "$work/with-odd.json" "$expected"
# The empty entry is skipped, so only relative.key is named.
row "an entry that is no absolute path" warn "secret file relative.key is not an absolute path" "secret file  is"
jq '.mcpSecretFiles -= ["", "relative.key"]' "$expected" >"$work/without-odd.json"
mv "$work/without-odd.json" "$expected"
mkdir -p "$keys"
printf 'secret\n' >"$a"
printf 'secret\n' >"$b"
chmod 600 "$a"
chmod 644 "$b"
row "one key readable by others" warn "b.key is readable beyond its owner" "a.key"
rm "$b"
ln -s "$a" "$b"
row "symlinked key" warn "b.key is a symlink" "readable beyond"
rm "$b"
mkdir "$b"
row "key is a directory" warn "b.key is not a regular file"
rmdir "$b"
printf 'secret\n' >"$b"
chmod 600 "$b"
chmod 000 "$keys"
[ ! -r "$keys" ] || fail "fixture" "this user reads mode-000 files; run the test as a user who cannot"
row "unsearchable directory" unknown "$keys cannot be searched"
chmod 700 "$keys"
row "private keys" ok "MCP servers are declared once and their secret files are private"

# Claude Code's user scope repeats two shared servers; a server of its own
# (playwright) is not a finding.
jq -n --arg first "$first" --arg second "$second" \
  '{mcpServers: {($first): {type: "http"}, ($second): {}, playwright: {}}}' >"$work/claude-real.json"
cp "$work/claude-real.json" "$claude"
row "claude user scope repeats" warn "user scope declares $first $second again" "playwright"
rm "$claude"
ln -s "$work/claude-real.json" "$claude"
row "claude config symlinked" warn ".claude.json is a symlink; Claude Code's user scope declares $first $second again"
rm "$claude"
mkdir "$claude"
row "claude config is a directory" unknown ".claude.json is not a regular file"
rmdir "$claude"
# Claude Code's config stays, with only its own server, through the
# OpenCode rows: it adds no finding of its own.
printf '%s\n' '{"mcpServers":{"playwright":{}}}' >"$claude"

jq -n --arg first "$first" '{mcp: {($first): {type: "remote"}}, theme: "x"}' >"$opencode"
row "opencode repeats" warn "opencode.json declares $first again"
printf 'not json' >"$opencode"
row "opencode not JSON" unknown "opencode.json is not JSON"
printf '%s\n' '{"mcp":[]}' >"$opencode"
row "opencode mcp not an object" unknown "opencode.json has mcp as a JSON array, not an object"
printf '%s\n' '[]' >"$opencode"
row "opencode not an object" unknown "opencode.json holds a JSON array, not an object"
chmod 644 "$b"
row "a finding beside an unreadable config" warn "b.key is readable beyond its owner; run chmod 600 on it; cannot tell: .*opencode.json holds a JSON array"
chmod 600 "$b"
printf '%s\n' '{"mcp":{}}' >"$opencode"
chmod 000 "$opencode"
row "opencode unreadable" unknown "opencode.json is unreadable"
chmod 600 "$opencode"
row "declared once" ok "MCP servers are declared once"

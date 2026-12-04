#!/usr/bin/env bash
# Fixture for the Homebrew removal lists `mac diff` prints: declared casks and
# App Store ids come from expected.json, installed state from brew and mas.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
lib="$here/../mise-tasks/mac/_lib"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s\n' "$1" >&2
  exit 1
}

cat >"$work/expected.json" <<'EOF'
{
  "casks": ["alpha", "beta"],
  "homebrew": { "cleanup": "zap", "masApps": { "One": 1111111111, "Two": 2222222222 } }
}
EOF

printf 'beta\nalpha\ngamma\n' >"$work/installed-casks"
removed=$(bash -c '. "$1"; cask_removals "$2" "$3"' _ "$lib" "$work/expected.json" "$work/installed-casks")
[ "$removed" = gamma ] || fail "cask_removals returned '$removed', want gamma"

cat >"$work/mas-list" <<'EOF'
 1111111111  One        (1.0)
 3333333333  Three Beta (2.0)
EOF
bash -c '. "$1"; installed_mas_apps' _ "$lib" <"$work/mas-list" >"$work/installed-mas"
grep -qx $'3333333333\tThree Beta' "$work/installed-mas" ||
  fail "installed_mas_apps did not keep the id and name: $(cat "$work/installed-mas")"

removed=$(bash -c '. "$1"; mas_removals "$2" "$3"' _ "$lib" "$work/expected.json" "$work/installed-mas")
[ "$(printf '%s' "$removed" | cut -f1)" = 3333333333 ] ||
  fail "mas_removals returned '$removed', want only id 3333333333"

printf 'ok homebrew cleanup\n'

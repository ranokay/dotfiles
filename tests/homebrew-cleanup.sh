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
bash -c 'set -euo pipefail; . "$1"; declared_casks "$2"' _ "$lib" "$work/expected.json" >"$work/declared-casks"
removed=$(bash -c 'set -euo pipefail; . "$1"; cask_removals "$2" "$3"' _ "$lib" "$work/declared-casks" "$work/installed-casks")
[ "$removed" = gamma ] || fail "cask_removals returned '$removed', want gamma"

cat >"$work/mas-list" <<'EOF'
 1111111111  One        (1.0)
 3333333333  Three Beta (2.0)
EOF
bash -c '. "$1"; installed_mas_apps' _ "$lib" <"$work/mas-list" >"$work/installed-mas"
grep -qx $'3333333333\tThree Beta' "$work/installed-mas" ||
  fail "installed_mas_apps did not keep the id and name: $(cat "$work/installed-mas")"

bash -c 'set -euo pipefail; . "$1"; declared_mas_apps "$2"' _ "$lib" "$work/expected.json" >"$work/declared-mas"
removed=$(bash -c 'set -euo pipefail; . "$1"; mas_removals "$2" "$3"' _ "$lib" "$work/declared-mas" "$work/installed-mas")
[ "$(printf '%s' "$removed" | cut -f1)" = 3333333333 ] ||
  fail "mas_removals returned '$removed', want only id 3333333333"

# An empty declaration must report every installed app, not swallow them:
# `NR == FNR` would hold for the installed file too and return nothing.
: >"$work/declared-mas-empty"
removed=$(bash -c 'set -euo pipefail; . "$1"; mas_removals "$2" "$3"' _ "$lib" "$work/declared-mas-empty" "$work/installed-mas")
[ "$(printf '%s\n' "$removed" | wc -l | tr -d ' ')" = 2 ] ||
  fail "mas_removals with an empty declaration returned '$removed', want both installed ids"
if ! grep -q 1111111111 <<<"$removed" || ! grep -q 3333333333 <<<"$removed"; then
  fail "mas_removals with an empty declaration lost an installed id: '$removed'"
fi

# A malformed expectations file must fail the declaration read, so `mac diff`
# exits 2 (error) instead of reporting every installed item as drift.
printf 'not json\n' >"$work/bad.json"
if bash -c 'set -euo pipefail; . "$1"; declared_casks "$2"' _ "$lib" "$work/bad.json" >/dev/null 2>&1; then
  fail "declared_casks accepted a malformed expectations file"
fi

printf 'ok homebrew cleanup\n'

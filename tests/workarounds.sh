#!/usr/bin/env bash
# Every workaround ID the code cites (WA-NNN) has its entry in
# docs/workarounds.md, every entry there is cited by some code, and no ID has
# two entries. Runs from the repository root, or from the check's copy of it.
set -euo pipefail

doc=docs/workarounds.md
code=(modules hosts vars packages lib flake.nix checks scripts mise-tasks treefmt.nix .github)

fail() {
  printf 'FAIL workarounds: %s\n' "$1" >&2
  exit 1
}

listed=$(grep -E '^## WA-[0-9]{3}: ' "$doc" | grep -oE 'WA-[0-9]{3}' | sort) || listed=
[ -n "$listed" ] || fail "$doc lists no WA-NNN entry"
duplicates=$(uniq -d <<<"$listed")
[ -z "$duplicates" ] || fail "listed twice in $doc: $(tr '\n' ' ' <<<"$duplicates")"

cited=$(grep -rhoE 'WA-[0-9]{3}' "${code[@]}" | sort -u) || cited=

unknown=$(comm -13 <(printf '%s\n' "$listed") <(printf '%s\n' "$cited") | sed '/^$/d')
[ -z "$unknown" ] || fail "cited but missing from $doc: $(tr '\n' ' ' <<<"$unknown")"
uncited=$(comm -23 <(printf '%s\n' "$listed") <(printf '%s\n' "$cited") | sed '/^$/d')
[ -z "$uncited" ] || fail "in $doc but cited nowhere: $(tr '\n' ' ' <<<"$uncited")"

printf 'ok workarounds: %s\n' "$(tr '\n' ' ' <<<"$listed")"

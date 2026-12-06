#!/usr/bin/env bash
# Every workaround ID the code cites (WA-NNN) has its entry in
# docs/workarounds.md, every entry there is cited by some code, and no ID has
# two entries. Runs from the repository root, or from the check's copy of it.
set -euo pipefail

doc=docs/workarounds.md
# The workarounds check in checks/default.nix copies exactly these paths; a
# path missing from its copy fails below instead of hiding citations.
code=(modules hosts vars packages lib flake.nix checks scripts mise-tasks treefmt.nix .github)

fail() {
  printf 'FAIL workarounds: %s\n' "$1" >&2
  exit 1
}

for path in "$doc" "${code[@]}"; do
  [ -e "$path" ] || fail "$path is missing"
done

# Only a heading's own ID: a later mention on the same line is no entry.
listed=$(grep -oE '^## WA-[0-9]{3}: ' "$doc" | grep -oE 'WA-[0-9]{3}' | sort) || listed=
[ -n "$listed" ] || fail "$doc lists no WA-NNN entry"
duplicates=$(uniq -d <<<"$listed")
[ -z "$duplicates" ] || fail "listed twice in $doc: $(tr '\n' ' ' <<<"$duplicates")"

# grep exits 1 when nothing matches and 2 when it cannot read a file.
status=0
cited=$(grep -rhoE 'WA-[0-9]{3}' "${code[@]}") || status=$?
[ "$status" -le 1 ] || fail "grep could not read the code (exit $status)"
cited=$(sort -u <<<"$cited")

unknown=$(comm -13 <(printf '%s\n' "$listed") <(printf '%s\n' "$cited") | sed '/^$/d')
[ -z "$unknown" ] || fail "cited but missing from $doc: $(tr '\n' ' ' <<<"$unknown")"
uncited=$(comm -23 <(printf '%s\n' "$listed") <(printf '%s\n' "$cited") | sed '/^$/d')
[ -z "$uncited" ] || fail "in $doc but cited nowhere: $(tr '\n' ' ' <<<"$uncited")"

printf 'ok workarounds: %s\n' "$(tr '\n' ' ' <<<"$listed")"

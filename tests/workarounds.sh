#!/usr/bin/env bash
# Every workaround ID the code cites (WA-NNN) has its entry in
# docs/workarounds.md, every entry there is cited by some code, and no ID has
# two entries. Every entry names its kind, how it is checked and when it was
# last reviewed; its canary, or its flake check, exists. Runs from the
# repository root, or from the check's copy of it.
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

# One line per entry: ID, kind, check and reviewed date, `-` when missing
# and `?` when its line holds more than the value. A heading clears all
# three, so the field list above the first entry never reaches one.
fields=$(awk '
  function flush() { if (id != "") print id, (kind == "" ? "-" : kind), (check == "" ? "-" : check), (reviewed == "" ? "-" : reviewed) }
  /^## WA-[0-9][0-9][0-9]: / { flush(); id = substr($2, 1, 6); kind = check = reviewed = ""; next }
  /^- \*\*Kind:\*\* / { kind = NF == 3 ? $3 : "?" }
  /^- \*\*Check:\*\* / { check = NF == 3 ? $3 : (NF == 4 && $3 == "check" ? ("check:" $4) : "?") }
  /^- \*\*Reviewed:\*\* / { reviewed = NF == 3 ? $3 : "?" }
  END { flush() }' "$doc")
canaries=checks/workaround-canaries.nix
[ -f "$canaries" ] || fail "$canaries is missing"
# Every problem with the fields and canaries, reported together.
problems=()
with_canary=
while read -r id kind check reviewed; do
  case $kind in
    defect | gap | requirement) ;;
    '?') problems+=("$id's Kind line holds more than defect, gap or requirement") ;;
    *) problems+=("$id has no Kind of defect, gap or requirement") ;;
  esac
  case $reviewed in
    '?') problems+=("$id's Reviewed line holds more than its date") ;;
    *)
      [[ $reviewed =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] ||
        problems+=("$id has no Reviewed date (YYYY-MM-DD)")
      ;;
  esac
  case $check in
    canary) with_canary+="$id"$'\n' ;;
    review) ;;
    check) problems+=("$id has a Check of check without the flake check's name") ;;
    check:*)
      name=${check#check:}
      # A plain attribute name, so the pattern matches it literally; nix fmt
      # writes a top-level check as `  name =`.
      if ! [[ $name =~ ^[a-z][a-z0-9-]*$ ]]; then
        problems+=("$id names the flake check '$name', which is no attribute name")
      elif ! grep -qE "^  $name =( |$)" checks/default.nix; then
        problems+=("$id names the flake check $name, which checks/default.nix lacks")
      fi
      ;;
    '?') problems+=("$id's Check line holds more than canary, check <name> or review") ;;
    *) problems+=("$id has no Check of canary, check <name> or review") ;;
  esac
done <<<"$fields"

# A canary is a top-level attribute named after its entry's ID; nix fmt
# keeps those at two spaces.
status=0
canaried=$(grep -oE '^  WA-[0-9]{3} =' "$canaries" | grep -oE 'WA-[0-9]{3}' | sort) || status=$?
[ "$status" -le 1 ] || fail "grep could not read $canaries (exit $status)"
with_canary=$(sed '/^$/d' <<<"$with_canary" | sort)
if [ "$canaried" != "$with_canary" ]; then
  # diff exits 1 on a difference, which here is the expected outcome.
  differ=$(diff <(printf '%s\n' "$with_canary") <(printf '%s\n' "$canaried") | grep -E '^[<>]' |
    sed 's/^</entry without canary:/; s/^>/canary without entry:/' | tr '\n' ' ') || true
  problems+=("canaries and entries marked canary differ: $differ")
fi

[ "${#problems[@]}" -eq 0 ] || fail "$(printf '\n  %s' "${problems[@]}")"
printf 'ok workarounds: %s\n' "$(tr '\n' ' ' <<<"$listed")"

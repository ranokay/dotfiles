#!/usr/bin/env bash
# The doctor power row against a stub pmset printing `pmset -g custom`. The
# declared values come from the generated expectations, so the test never
# repeats them: matching output is ok, a changed value warns naming it, a
# Mac without a battery checks only the adapter, and a failing pmset is
# unknown.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
expected=$MAC_GENERATED_EXPECTED
jq -e '.power.battery and .power.ac and ([.power[][]] | all(type == "number"))' "$expected" >/dev/null ||
  fail "fixture" "expected.json lacks numeric .power.battery and .power.ac"
total=$(jq '[.power[][]] | length' "$expected")
ac_total=$(jq '.power.ac | length' "$expected")

# What pmset prints for a set of values: a header per source, then one
# indented "key value" line each, among keys nothing declares.
block() { # header jq-path
  printf '%s\n Sleep On Power Button 1\n hibernatemode        3\n' "$1"
  jq -r "$2 | to_entries[] | \"\\(.key)\\t\\(.value)\"" "$expected" | awk -F '\t' '{ printf " %-20s %s\n", $1, $2 }'
}

mkdir "$work/bin"
cat >"$work/bin/pmset" <<'EOF'
#!/usr/bin/env bash
[ "$*" = "-g custom" ] || exit 2
[ -z "${STUB_FAIL:-}" ] || exit 1
cat "$STUB_OUT"
EOF
chmod +x "$work/bin/pmset"

row() { # name want-status want-detail
  local out code=0 status detail
  out=$(env MAC_NO_PROFILE_PATH=1 MAC_PMSET="$work/bin/pmset" STUB_OUT="$work/out" \
    usage_json=true MAC_FIXTURE=1 MAC_FIXTURE_ONLY=power MAC_EXPECTED="$expected" \
    bash "$here/../mise-tasks/mac/doctor") || code=$?
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "power") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "power") | .detail')
  [ "$status" = "$2" ] || fail "$1" "status [$status], want [$2] ($out)"
  [ "$detail" = "$3" ] || fail "$1" "detail [$detail], want [$3]"
  if [ "$2" = ok ]; then
    [ "$code" -eq 0 ] || fail "$1" "exit $code, want 0"
  else
    [ "$code" -eq 1 ] || fail "$1" "exit $code, want 1"
  fi
  printf 'ok %s\n' "$1"
}

{
  block "Battery Power:" .power.battery
  block "AC Power:" .power.ac
} >"$work/out"
row "every value matches" ok "$total declared values match"

# A changed value warns, naming the source, the value and the declaration.
want=$(jq -r '.power.ac.displaysleep' "$expected")
sed -E "/^AC Power:/,\$ s/^( displaysleep +)[0-9]+$/\\1$((want + 5))/" "$work/out" >"$work/drift"
mv "$work/drift" "$work/out"
row "a drifted value" warn \
  "1 of $total drifted: ac displaysleep $((want + 5)), declared $want; mac apply sets them"

# A value pmset does not print at all is unset.
grep -v '^ powernap' "$work/out" >"$work/missing"
mv "$work/missing" "$work/out"
case $(env MAC_NO_PROFILE_PATH=1 MAC_PMSET="$work/bin/pmset" STUB_OUT="$work/out" usage_json=true \
  MAC_FIXTURE=1 MAC_FIXTURE_ONLY=power MAC_EXPECTED="$expected" bash "$here/../mise-tasks/mac/doctor" || true) in
  *"battery powernap unset, declared"*"ac powernap unset, declared"*) printf 'ok an unset value\n' ;;
  *) fail "an unset value" "no unset rows" ;;
esac

# No battery: only the adapter's values are checked.
block "AC Power:" .power.ac >"$work/out"
row "no battery" ok "$ac_total declared values match"

STUB_FAIL=1 row "pmset fails" unknown "pmset -g custom failed"

printf 'ok doctor power\n'

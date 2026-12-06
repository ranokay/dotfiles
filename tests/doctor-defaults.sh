#!/usr/bin/env bash
# The doctor defaults row. A root-owned value that cannot be read is neither
# drift nor a match: the row counts it separately instead of reporting every
# declared value as matching. A stub `defaults` answers from a table.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"

mkdir -p "$work/bin"
cat >"$work/bin/defaults" <<'EOF'
#!/usr/bin/env bash
# defaults [-currentHost] read <domain> <key>: answer from DEFAULTS_TABLE.
[ "$1" = -currentHost ] && shift
awk -F '\t' -v d="$2" -v k="$3" '$1 == d && $2 == k { print $3; found = 1 } END { exit !found }' "$DEFAULTS_TABLE"
EOF
chmod +x "$work/bin/defaults"

row() { # name table want-status want-detail
  local out status detail
  out=$(env PATH="$work/bin:$PATH" DEFAULTS_TABLE="$2" usage_json=true \
    MAC_FIXTURE=1 MAC_FIXTURE_ONLY=defaults MAC_EXPECTED="$work/expected.json" \
    bash "$here/../mise-tasks/mac/doctor") || true
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "defaults") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "defaults") | .detail')
  [ "$status" = "$3" ] || fail "$1" "status [$status], want [$3] ($out)"
  [ "$detail" = "$4" ] || fail "$1" "detail [$detail], want [$4]"
  printf 'ok %s\n' "$1"
}

jq '.defaults = [
  { domain: "com.example.user", key: "A", value: "1", byHost: false },
  { domain: "/Library/Preferences/com.example.root", key: "B", value: "1", byHost: false },
  { domain: "/Library/Preferences/com.example.root", key: "C", value: "0", byHost: false }
]' "$MAC_GENERATED_EXPECTED" >"$work/expected.json"

printf 'com.example.user\tA\t1\n/Library/Preferences/com.example.root\tB\t1\n/Library/Preferences/com.example.root\tC\t0\n' >"$work/all"
row "all readable" "$work/all" ok "3 of 3 declared values match the running system"

printf 'com.example.user\tA\t1\n/Library/Preferences/com.example.root\tC\t0\n' >"$work/one-unreadable"
row "one unreadable" "$work/one-unreadable" ok \
  "2 of 3 declared values match the running system; 1 unreadable, not checked"

printf 'com.example.user\tA\t2\n/Library/Preferences/com.example.root\tC\t0\n' >"$work/drift"
row "drift and unreadable" "$work/drift" warn \
  "1 of 3 drifted; 1 unreadable, not checked: com.example.user.A=2 (want 1)"

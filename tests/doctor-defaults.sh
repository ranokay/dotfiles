#!/usr/bin/env bash
# The doctor defaults row. A root-owned value that cannot be read is neither
# drift nor a match: the row counts it separately instead of reporting every
# declared value as matching. A stub `defaults` answers from a table, and from
# a second table for -currentHost reads, so a byHost key read from the wrong
# domain is caught. The expectations are the generated file with only
# `.defaults` replaced: a format change in the generator that breaks the
# reader fails here.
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
# defaults [-currentHost] read <domain> <key>: answer from DEFAULTS_TABLE,
# or from DEFAULTS_HOST_TABLE for -currentHost.
table=${DEFAULTS_TABLE:?}
if [ "$1" = -currentHost ]; then
  table=${DEFAULTS_HOST_TABLE:?}
  shift
fi
awk -F '\t' -v d="$2" -v k="$3" '$1 == d && $2 == k { print $3; found = 1 } END { exit !found }' "$table"
EOF
chmod +x "$work/bin/defaults"

# The by-host answer is right only in the -currentHost domain; the plain
# domain disagrees, so reading the wrong one shows as drift.
printf 'com.example.host\tD\t1\n' >"$work/host"

row() { # name table want-status want-detail
  local out status detail
  # MAC_NO_PROFILE_PATH keeps _lib from putting the Nix profile ahead of the
  # stub.
  out=$(env MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" DEFAULTS_TABLE="$2" \
    DEFAULTS_HOST_TABLE="$work/host" usage_json=true \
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
  { domain: "/Library/Preferences/com.example.root", key: "C", value: "0", byHost: false },
  { domain: "com.example.host", key: "D", value: "1", byHost: true }
]' "$MAC_GENERATED_EXPECTED" >"$work/expected.json"

plain='com.example.user\tA\t1\n/Library/Preferences/com.example.root\tC\t0\ncom.example.host\tD\t0\n'

# shellcheck disable=SC2059 # the tables are format strings on purpose
printf "${plain}/Library/Preferences/com.example.root\tB\t1\n" >"$work/all"
row "all readable" "$work/all" ok "4 of 4 declared values match the running system"

# shellcheck disable=SC2059
printf "$plain" >"$work/one-unreadable"
row "one unreadable" "$work/one-unreadable" ok \
  "3 of 4 declared values match the running system; 1 unreadable, not checked"

printf 'com.example.user\tA\t2\n/Library/Preferences/com.example.root\tC\t0\n' >"$work/drift"
row "drift and unreadable" "$work/drift" warn \
  "1 of 4 drifted; 1 unreadable, not checked: com.example.user.A=2 (want 1)"

printf '' >"$work/host"
row "by-host key read from the host domain" "$work/all" warn \
  "1 of 4 drifted: com.example.host.D= (want 1)"

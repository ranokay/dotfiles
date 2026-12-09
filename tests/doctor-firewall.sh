#!/usr/bin/env bash
# The doctor firewall row against a stub socketfilterfw that prints the real
# tool's lines. A declared firewall that is off fails, stealth or signed drift
# warns, and a tool that prints nothing is unknown.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
expected=$work/expected.json
jq '.firewall = {enable: true, stealth: true, signed: true}' "$MAC_GENERATED_EXPECTED" >"$expected"

# STUB_STATE, STUB_STEALTH and STUB_SIGNED pick each answer; "none" prints
# nothing and fails, the way a missing tool reads.
cat >"$work/socketfilterfw" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  --getglobalstate) answer=$STUB_STATE on="Firewall is enabled. (State = 1)" off="Firewall is disabled. (State = 0)" ;;
  --getstealthmode) answer=$STUB_STEALTH on="Firewall stealth mode is on" off="Firewall stealth mode is off" ;;
  --getallowsigned) answer=$STUB_SIGNED on="Automatically allow built-in signed software ENABLED." off="Automatically allow built-in signed software DISABLED." ;;
  *) exit 2 ;;
esac
case "$answer" in
  on) printf '%s\n' "$on" ;;
  off) printf '%s\n' "$off" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$work/socketfilterfw"

row() { # name state stealth signed want-status want-detail
  local name=$1 want_status=$5 want_detail=$6 out code=0 status detail
  out=$(env MAC_NO_PROFILE_PATH=1 MAC_SOCKETFILTERFW="$work/socketfilterfw" \
    STUB_STATE="$2" STUB_STEALTH="$3" STUB_SIGNED="$4" \
    usage_json=true MAC_FIXTURE=1 MAC_FIXTURE_ONLY=firewall MAC_EXPECTED="$expected" \
    bash "$here/../mise-tasks/mac/doctor") || code=$?
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "firewall") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "firewall") | .detail')
  [ "$status" = "$want_status" ] || fail "$name" "status [$status], want [$want_status] ($out)"
  [ "$detail" = "$want_detail" ] || fail "$name" "detail [$detail], want [$want_detail]"
  case "$want_status" in
    ok) [ "$code" -eq 0 ] || fail "$name" "exit $code, want 0" ;;
    *) [ "$code" -eq 1 ] || fail "$name" "exit $code, want 1" ;;
  esac
  printf 'ok %s\n' "$name"
}

row "as declared" on on on ok "declared firewall state is active"
row "firewall off" off on on fail "firewall=Firewall is disabled. (State = 0); run mac apply"
row "stealth off" on off on warn "stealth=Firewall stealth mode is off; run mac apply"
row "signed off" on on off warn \
  "signed=Automatically allow built-in signed software DISABLED.; run mac apply"
unreadable="socketfilterfw reported no global state, stealth mode or signed-software setting"
row "unreadable state" none on on unknown "$unreadable"
row "unreadable stealth mode" on none on unknown "$unreadable"
row "unreadable signed setting" on on none unknown "$unreadable"

printf 'ok doctor firewall\n'

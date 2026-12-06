#!/usr/bin/env bash
# The doctor signing row (ADR 0019) against stub security and ssh-add. The
# fingerprint comes from the generated expectations' public key through the
# real ssh-keygen, so the test never repeats the key.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
item=$(jq -r '.signing.keychainItem' "$MAC_GENERATED_EXPECTED")
socket=$(jq -r '.signing.socket' "$MAC_GENERATED_EXPECTED")
fingerprint=$(ssh-keygen -lf - <<<"$(jq -r '.signing.publicKey' "$MAC_GENERATED_EXPECTED")" | awk '{ print $2 }')

mkdir "$work/bin"
cat >"$work/bin/security" <<'EOF2'
#!/usr/bin/env bash
[ "$1 $2 $3" = "find-generic-password -s $STUB_ITEM" ] || exit 2
[ -z "${NO_ITEM:-}" ] || exit 44
EOF2
cat >"$work/bin/ssh-add" <<'EOF2'
#!/usr/bin/env bash
[ "$SSH_AUTH_SOCK" = "$STUB_SOCKET" ] || exit 2
case $AGENT in
  holds) printf '256 %s test (ED25519)\n' "$STUB_FINGERPRINT" ;;
  other) printf '256 SHA256:other test (ED25519)\n' ;;
  empty) printf 'The agent has no identities.\n'; exit 1 ;;
  *) exit 2 ;;
esac
EOF2
chmod +x "$work/bin/security" "$work/bin/ssh-add"

row() { # name agent want-status want-detail [env...]
  local name=$1 agent=$2 want_status=$3 want_detail=$4 out status detail
  shift 4
  out=$(env MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" MAC_SECURITY="$work/bin/security" \
    STUB_ITEM="$item" STUB_SOCKET="$socket" STUB_FINGERPRINT="$fingerprint" AGENT="$agent" "$@" \
    usage_json=true MAC_FIXTURE=1 MAC_FIXTURE_ONLY=signing MAC_EXPECTED="$MAC_GENERATED_EXPECTED" \
    bash "$here/../mise-tasks/mac/doctor") || true
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "signing") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "signing") | .detail')
  [ "$status" = "$want_status" ] || fail "$name" "status [$status], want [$want_status] ($out)"
  [ "$detail" = "$want_detail" ] || fail "$name" "detail [$detail], want [$want_detail]"
  printf 'ok %s\n' "$name"
}

row "agent holds the key" holds ok "agent holds $fingerprint"
row "agent empty" empty ok "agent up; $fingerprint loads from 1Password at the next signature"
row "agent holds another key" other warn "the agent at $socket holds other keys, not $fingerprint"
row "agent down" down warn "no signing agent answers at $socket; launchd starts it at login (mac apply)"
row "no Keychain item" holds warn \
  "no login Keychain item $item; commits cannot be signed (docs/runbook.md)" NO_ITEM=1

printf 'ok doctor signing\n'

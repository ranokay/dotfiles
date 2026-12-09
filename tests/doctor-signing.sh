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
jq -e '[.signing | .keychainItem, .socket, .publicKey] | all(type == "string" and length > 0)' \
  "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "fixture" "expected.json lacks a non-empty .signing.keychainItem, .socket or .publicKey"
item=$(jq -r '.signing.keychainItem' "$MAC_GENERATED_EXPECTED")
# The real socket path may exist on the machine running the check; a socket
# in $work keeps the agent-down rows independent of it.
socket=$work/signing.sock
expected=$work/expected.json
jq --arg socket "$socket" '.signing.socket = $socket' "$MAC_GENERATED_EXPECTED" >"$expected"
fingerprint=$(ssh-keygen -lf - <<<"$(jq -r '.signing.publicKey' "$MAC_GENERATED_EXPECTED")" | awk '{ print $2 }') ||
  fingerprint=
[ -n "$fingerprint" ] || fail "fixture" "ssh-keygen cannot fingerprint .signing.publicKey"

mkdir "$work/bin"
cat >"$work/bin/security" <<'EOF2'
#!/usr/bin/env bash
[ "$1 $2 $3" = "find-generic-password -s $STUB_ITEM" ] || exit 2
[ -z "${STUB_NO_ITEM:-}" ] || exit 44
# Without -w, security prints the item's attributes, never the secret.
printf 'keychain: "/fixture/login.keychain-db"\nclass: "genp"\n'
EOF2
cat >"$work/bin/ssh-add" <<'EOF2'
#!/usr/bin/env bash
[ "$SSH_AUTH_SOCK" = "$STUB_SOCKET" ] || exit 2
case $STUB_AGENT in
  holds) printf '256 %s test (ED25519)\n' "$STUB_FINGERPRINT" ;;
  other) printf '256 SHA256:other test (ED25519)\n' ;;
  comment) printf '256 SHA256:other %s (ED25519)\n' "$STUB_FINGERPRINT" ;;
  empty) printf 'The agent has no identities.\n'; exit 1 ;;
  *) exit 2 ;;
esac
EOF2
chmod +x "$work/bin/security" "$work/bin/ssh-add"

# doctor exits 0 when every row is ok and 1 when one warns or fails; anything
# else, or a missing row, is a crash. Signing that cannot work fails; another
# key in a working agent only warns.
row() { # name agent want-status want-detail [env...]
  local name=$1 agent=$2 want_status=$3 want_detail=$4 out code=0 status detail
  shift 4
  out=$(env MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" MAC_SECURITY="$work/bin/security" \
    STUB_ITEM="$item" STUB_SOCKET="$socket" STUB_FINGERPRINT="$fingerprint" STUB_AGENT="$agent" "$@" \
    usage_json=true MAC_FIXTURE=1 MAC_FIXTURE_ONLY=signing MAC_EXPECTED="$expected" \
    bash "$here/../mise-tasks/mac/doctor") || code=$?
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "signing") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "signing") | .detail')
  [ "$status" = "$want_status" ] || fail "$name" "status [$status], want [$want_status] ($out)"
  [ "$detail" = "$want_detail" ] || fail "$name" "detail [$detail], want [$want_detail]"
  if [ "$want_status" = ok ]; then
    [ "$code" -eq 0 ] || fail "$name" "exit $code, want 0"
  else
    [ "$code" -eq 1 ] || fail "$name" "exit $code, want 1"
  fi
  printf 'ok %s\n' "$name"
}

row "agent holds the key" holds ok "agent holds $fingerprint"
row "agent empty" empty ok "agent up; $fingerprint loads from 1Password at the next signature"
row "agent holds another key" other warn "the agent at $socket holds other keys, not $fingerprint"
row "a key comment holding the fingerprint is another key" comment warn \
  "the agent at $socket holds other keys, not $fingerprint"
row "agent down" down fail "no signing agent answers at $socket; launchd starts it at login (mac apply)"
# A crashed agent leaves its socket file behind; any file there is enough.
: >"$socket"
row "socket with no agent" down fail \
  "nothing answers at $socket; restart the agent: launchctl kickstart -k gui/$(id -u)/org.nix-community.home.signing-ssh-agent"
rm -f "$socket"
row "no Keychain item" holds fail \
  "login Keychain item $item missing or locked; commits cannot be signed (docs/runbook.md)" STUB_NO_ITEM=1

# Expectations without the signing fields are an error (2) that says to apply,
# not a crash inside the row.
name="expectations without signing"
jq 'del(.signing)' "$expected" >"$work/partial.json"
code=0
out=$(env MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" usage_json=true MAC_FIXTURE=1 \
  MAC_FIXTURE_ONLY=signing MAC_EXPECTED="$work/partial.json" \
  bash "$here/../mise-tasks/mac/doctor" 2>&1) || code=$?
[ "$code" -eq 2 ] || fail "$name" "exit $code, want 2: $out"
case $out in
  *"are incomplete; run mac apply"*) ;;
  *) fail "$name" "does not say to apply: $out" ;;
esac
printf 'ok %s\n' "$name"

printf 'ok doctor signing\n'

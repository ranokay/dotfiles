#!/usr/bin/env bash
# git-ssh-sign (ADR 0019) against a real ssh-agent and ssh-keygen, with stub
# op and security. The key is generated here, so no private key is checked
# in. The wrapper must load the key once through op, sign with it, use a
# private agent when the signing agent is down, take an exported token before
# the Keychain, and fail fast without ever calling op when there is no token.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script=$here/../modules/home/signing/git-ssh-sign.sh
# Unix socket paths are short on macOS; keep the agent's under /tmp.
scratch=$(mktemp -d /tmp/sign.XXXXXX)
agent_pid=
trap 'if [ -n "$agent_pid" ]; then kill "$agent_pid" 2>/dev/null || true; fi; rm -rf "$scratch"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

ssh-keygen -q -t ed25519 -N "" -C test -f "$scratch/key"
public=$(awk '{ print $1 " " $2 }' "$scratch/key.pub")
printf 'test@example.com %s\n' "$public" >"$scratch/allowed"

mkdir "$scratch/bin"
cat >"$scratch/bin/op" <<EOF
#!/usr/bin/env bash
printf 'op %s\n' "\$*" >>"$scratch/calls"
[ "\${OP_SERVICE_ACCOUNT_TOKEN:-}" = test-token ] || { printf 'op: not signed in\n' >&2; exit 1; }
cat "$scratch/key"
EOF
cat >"$scratch/bin/security" <<EOF
#!/usr/bin/env bash
printf 'security %s\n' "\$*" >>"$scratch/calls"
[ -z "\${SECURITY_FAIL:-}" ] || exit 44
printf 'test-token\n'
EOF
chmod +x "$scratch/bin/op" "$scratch/bin/security"

export SIGNING_SOCKET=$scratch/signing.sock
export SIGNING_KEY=$public
export SIGNING_REF="op://vault/item/private key?ssh-format=openssh"
export SIGNING_KEYCHAIN_ITEM=test.signing.op-token
export SECURITY=$scratch/bin/security
export PATH="$scratch/bin:$PATH"
unset OP_SERVICE_ACCOUNT_TOKEN SSH_AGENT_PID

start_agent() {
  rm -f "$SIGNING_SOCKET"
  ssh-agent -D -a "$SIGNING_SOCKET" >/dev/null 2>&1 &
  agent_pid=$!
  for _ in $(seq 50); do
    [ -S "$SIGNING_SOCKET" ] && return 0
    sleep 0.1
  done
  fail "agent" "no socket at $SIGNING_SOCKET"
}

stop_agent() {
  kill "$agent_pid"
  wait "$agent_pid" 2>/dev/null || true
  agent_pid=
  rm -f "$SIGNING_SOCKET"
}

# Signs the way git does: a literal key file and -U, so the agent signs.
sign() { # name
  local message=$scratch/$1.msg
  printf 'commit %s\n' "$1" >"$message"
  rm -f "$message.sig"
  bash "$script" -Y sign -n git -f "$scratch/key.pub" -U "$message" >"$scratch/out" 2>&1
}

verify() { # name
  local message=$scratch/$1.msg
  ssh-keygen -Y verify -f "$scratch/allowed" -I test@example.com -n git \
    -s "$message.sig" <"$message" >/dev/null 2>&1 || fail "$1" "signature does not verify"
}

calls() { # pattern
  grep -c -- "$1" "$scratch/calls" 2>/dev/null || true
}

start_agent

name="loads the key once, then signs"
: >"$scratch/calls"
sign first || fail "$name" "$(cat "$scratch/out")"
verify first
[ "$(calls '^op read')" = 1 ] || fail "$name" "op read $(calls '^op read') times, want 1"
sign second || fail "$name" "$(cat "$scratch/out")"
verify second
[ "$(calls '^op read')" = 1 ] || fail "$name" "op read again although the agent holds the key"
printf 'ok %s\n' "$name"

name="private agent when the signing agent is down"
stop_agent
: >"$scratch/calls"
mkdir "$scratch/tmp"
TMPDIR=$scratch/tmp sign down || fail "$name" "$(cat "$scratch/out")"
verify down
[ "$(calls '^op read')" = 1 ] || fail "$name" "op read $(calls '^op read') times, want 1"
# The private agent stops with the wrapper and its directory goes too.
# Read ps whole first: grep -q exiting early would SIGPIPE ps and, under
# pipefail, hide the match.
procs=$(ps -ax -o command=)
if grep -qF -- "$scratch/tmp/" <<<"$procs"; then
  fail "$name" "the private agent outlived the signature"
fi
[ -z "$(ls -A "$scratch/tmp")" ] || fail "$name" "left $(ls -A "$scratch/tmp")"
printf 'ok %s\n' "$name"

name="exported token before the Keychain"
start_agent
: >"$scratch/calls"
OP_SERVICE_ACCOUNT_TOKEN=test-token SECURITY_FAIL=1 sign exported || fail "$name" "$(cat "$scratch/out")"
verify exported
[ "$(calls '^security')" = 0 ] || fail "$name" "security ran although the token was exported"
printf 'ok %s\n' "$name"

name="no token fails fast without op"
stop_agent
start_agent
: >"$scratch/calls"
status=0
started=$(date +%s)
SECURITY_FAIL=1 sign none || status=$?
[ "$status" -ne 0 ] || fail "$name" "signed without a token"
[ $(($(date +%s) - started)) -le 2 ] || fail "$name" "took more than 2 s"
grep -qF "the login Keychain item test.signing.op-token is missing or locked" "$scratch/out" ||
  fail "$name" "message does not name the Keychain item: $(cat "$scratch/out")"
[ "$(calls '^op')" = 0 ] || fail "$name" "op ran without a token"
[ ! -e "$scratch/none.msg.sig" ] || fail "$name" "a signature was written"
printf 'ok %s\n' "$name"

printf 'ok git-ssh-sign\n'

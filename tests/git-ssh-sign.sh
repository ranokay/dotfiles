#!/usr/bin/env bash
# git-ssh-sign (ADR 0019) against a real ssh-agent and ssh-keygen, with stub
# op and security. The keys are generated here, so no private key is checked
# in. The wrapper must load the key once through op, sign with it, leave
# verification alone, use a private agent when the signing agent is down,
# take an exported token before the Keychain, name a 1Password key that is
# not the declared one, sign with the declared key beside a stray one, say
# when op cannot read the key, and fail fast without ever calling op when
# there is no token.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script=$here/../modules/home/signing/git-ssh-sign.sh
# A Unix socket path is at most 104 bytes on macOS, and the build sandbox's
# TMPDIR is long; /tmp keeps the agent's socket short. The keys are throwaway
# test keys in a directory mkdtemp(3) creates 0700.
scratch=$(mktemp -d /tmp/sign.XXXXXX)
agent_pid=
trap 'if [ -n "$agent_pid" ]; then kill "$agent_pid" 2>/dev/null || true; fi; rm -rf "$scratch"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

ssh-keygen -q -t ed25519 -N "" -C test -f "$scratch/key"
ssh-keygen -q -t ed25519 -N "" -C other -f "$scratch/other"
public=$(awk '{ print $1 " " $2 }' "$scratch/key.pub")
printf 'test@example.com %s\n' "$public" >"$scratch/allowed"

# op serves the declared key, or with OP_KEY=other a different one.
mkdir "$scratch/bin"
cat >"$scratch/bin/op" <<EOF
#!/usr/bin/env bash
printf 'op %s\n' "\$*" >>"$scratch/calls"
[ "\${OP_SERVICE_ACCOUNT_TOKEN:-}" = test-token ] || { printf 'op: not signed in\n' >&2; exit 1; }
cat "$scratch/\${OP_KEY:-key}"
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

# The signing agent is a child of this test; crash_agent and the EXIT trap
# stop it, and a second start replaces the first.
start_agent() {
  if [ -n "$agent_pid" ]; then
    kill "$agent_pid" 2>/dev/null || true
    wait "$agent_pid" 2>/dev/null || true
  fi
  rm -f "$SIGNING_SOCKET"
  ssh-agent -D -a "$SIGNING_SOCKET" >/dev/null 2>&1 &
  agent_pid=$!
  for _ in $(seq 50); do
    [ -S "$SIGNING_SOCKET" ] && return 0
    sleep 0.1
  done
  fail "agent" "no socket at $SIGNING_SOCKET"
}

# A crash: SIGKILL leaves the socket file behind with nothing listening, the
# state launchd's agent is in between dying and its restart.
crash_agent() {
  kill -KILL "$agent_pid"
  wait "$agent_pid" 2>/dev/null || true
  agent_pid=
  [ -S "$SIGNING_SOCKET" ] || fail "agent" "the crash left no socket behind"
}

# An agent that is up and holds no key, as after a restart.
empty_agent() {
  SSH_AUTH_SOCK=$SIGNING_SOCKET ssh-add -D >/dev/null 2>&1 || fail "agent" "cannot empty the agent"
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
  [ -f "$scratch/calls" ] || {
    printf '0\n'
    return
  }
  grep -c -- "$1" "$scratch/calls" || true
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

# git log --show-signature runs the program with -Y verify: an empty agent
# and no token must not matter.
name="verification needs no key"
empty_agent
: >"$scratch/calls"
SECURITY_FAIL=1 bash "$script" -Y verify -f "$scratch/allowed" -I test@example.com -n git \
  -s "$scratch/first.msg.sig" <"$scratch/first.msg" >"$scratch/out" 2>&1 ||
  fail "$name" "$(cat "$scratch/out")"
[ "$(calls '^op')" = 0 ] || fail "$name" "op ran to verify"
[ "$(calls '^security')" = 0 ] || fail "$name" "security ran to verify"
printf 'ok %s\n' "$name"

name="private agent when the signing agent is down"
crash_agent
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

name="a different key in 1Password is named and not kept"
empty_agent
status=0
OP_KEY=other sign other || status=$?
[ "$status" -ne 0 ] || fail "$name" "signed with a key that is not the declared one"
held=$(ssh-keygen -lf "$scratch/other.pub" | awk '{ print $2 }')
declared=$(ssh-keygen -lf "$scratch/key.pub" | awk '{ print $2 }')
grep -qF "($held) is not vars.signing.publicKey ($declared)" "$scratch/out" ||
  fail "$name" "message does not name both keys: $(cat "$scratch/out")"
[ ! -e "$scratch/other.msg.sig" ] || fail "$name" "a signature was written"
status=0
SSH_AUTH_SOCK=$SIGNING_SOCKET ssh-add -l >/dev/null 2>&1 || status=$?
[ "$status" -eq 1 ] || fail "$name" "the agent kept the stray key (ssh-add -l exit $status)"
printf 'ok %s\n' "$name"

# -Ysign is -Y sign written as one word.
name="-Ysign signs too"
empty_agent
: >"$scratch/calls"
printf 'commit joined\n' >"$scratch/joined.msg"
bash "$script" -Ysign -n git -f "$scratch/key.pub" -U "$scratch/joined.msg" >"$scratch/out" 2>&1 ||
  fail "$name" "$(cat "$scratch/out")"
verify joined
[ "$(calls '^op read')" = 1 ] || fail "$name" "op read $(calls '^op read') times, want 1"
printf 'ok %s\n' "$name"

# The agent holds only signing keys, but one added by hand must not change
# which key signs: the declared key loads beside it and the signature is its.
name="a stray key in the agent does not sign"
empty_agent
SSH_AUTH_SOCK=$SIGNING_SOCKET ssh-add -q "$scratch/other" 2>/dev/null || fail "$name" "cannot add the stray key"
: >"$scratch/calls"
sign stray || fail "$name" "$(cat "$scratch/out")"
verify stray
[ "$(calls '^op read')" = 1 ] || fail "$name" "op read $(calls '^op read') times, want 1"
printf 'ok %s\n' "$name"

# A revoked token: op's own error reaches the terminal above the wrapper's,
# and nothing is signed or loaded.
name="op cannot read the key"
empty_agent
status=0
OP_SERVICE_ACCOUNT_TOKEN=revoked sign revoked || status=$?
[ "$status" -ne 0 ] || fail "$name" "signed although op failed"
grep -qF "op: not signed in" "$scratch/out" || fail "$name" "op's error is hidden: $(cat "$scratch/out")"
grep -qF "cannot load the signing key from $SIGNING_REF" "$scratch/out" ||
  fail "$name" "message does not name the reference: $(cat "$scratch/out")"
[ ! -e "$scratch/revoked.msg.sig" ] || fail "$name" "a signature was written"
status=0
SSH_AUTH_SOCK=$SIGNING_SOCKET ssh-add -l >/dev/null 2>&1 || status=$?
[ "$status" -eq 1 ] || fail "$name" "the agent is not empty (ssh-add -l exit $status)"
printf 'ok %s\n' "$name"

# Failing fast is never calling op: without a token nothing can wait on the
# network or the desktop app.
name="no token fails fast without op"
empty_agent
: >"$scratch/calls"
status=0
SECURITY_FAIL=1 sign none || status=$?
[ "$status" -ne 0 ] || fail "$name" "signed without a token"
grep -qF "the login Keychain item test.signing.op-token is missing or locked" "$scratch/out" ||
  fail "$name" "message does not name the Keychain item: $(cat "$scratch/out")"
[ "$(calls '^op')" = 0 ] || fail "$name" "op ran without a token"
[ ! -e "$scratch/none.msg.sig" ] || fail "$name" "a signature was written"
printf 'ok %s\n' "$name"

printf 'ok git-ssh-sign\n'

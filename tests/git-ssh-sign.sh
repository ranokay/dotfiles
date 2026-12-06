#!/usr/bin/env bash
# git-ssh-sign (ADR 0019) against a real ssh-agent and ssh-keygen, with stub
# op and security. The keys are generated here, so no private key is checked
# in. The wrapper must load the key once through op, sign with it, leave
# verification alone, use a private agent when the signing agent is down,
# take an exported token before the Keychain, name a 1Password key that is
# not the declared one and remove only that key, sign with the declared key
# beside a stray one, say when the key cannot be read or loaded, and fail
# fast without ever calling op when there is no token.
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
ssh-keygen -q -t ed25519 -N "" -C hand -f "$scratch/hand"
printf 'not a key\n' >"$scratch/garbage"
public=$(awk '{ print $1 " " $2 }' "$scratch/key.pub")
printf 'test@example.com %s\n' "$public" >"$scratch/allowed"

# op serves the declared key, or with OP_KEY another file in $scratch.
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

# Fails the wrapper's second ssh-add -L once, as an agent that drops the
# connection would. The wrapper lists the keys four times when the loaded key
# is the wrong one: loaded(), the list before the load, loaded() again and
# the list after it; the second is the one whose loss matters.
real_ssh_add=$(command -v ssh-add)
mkdir "$scratch/flaky"
cat >"$scratch/flaky/ssh-add" <<EOF
#!/usr/bin/env bash
if [ "\$1" = -L ]; then
  n=\$((\$(cat "$scratch/lists" 2>/dev/null || echo 0) + 1))
  printf '%s' "\$n" >"$scratch/lists"
  [ "\$n" -ne 2 ] || exit 2
fi
exec "$real_ssh_add" "\$@"
EOF
chmod +x "$scratch/flaky/ssh-add"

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
  local message=$scratch/$1.msg out
  out=$(ssh-keygen -Y verify -f "$scratch/allowed" -I test@example.com -n git \
    -s "$message.sig" <"$message" 2>&1) || fail "$1" "signature does not verify: $out"
}

fingerprint() { # public-key-file
  ssh-keygen -lf "$1" | awk '{ print $2 }'
}

# The agent's fingerprints, one per line; empty when it holds none.
agent_keys() {
  local listed status=0
  listed=$(SSH_AUTH_SOCK=$SIGNING_SOCKET ssh-add -l 2>/dev/null) || status=$?
  [ "$status" -le 1 ] || fail "agent" "ssh-add -l exit $status"
  [ "$status" -eq 1 ] || awk '{ print $2 }' <<<"$listed"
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
# ssh-agent -k sends SIGTERM without waiting, so allow the agent five seconds
# to go. Read ps whole first: grep -q exiting early would SIGPIPE ps and,
# under pipefail, hide the match.
gone=false
for _ in $(seq 50); do
  procs=$(ps -ax -o command=)
  if ! grep -qF -- "$scratch/tmp/" <<<"$procs"; then
    gone=true
    break
  fi
  sleep 0.1
done
[ "$gone" = true ] || fail "$name" "the private agent outlived the signature"
[ -z "$(ls -A "$scratch/tmp")" ] || fail "$name" "left $(ls -A "$scratch/tmp")"
printf 'ok %s\n' "$name"

name="exported token before the Keychain"
start_agent
: >"$scratch/calls"
OP_SERVICE_ACCOUNT_TOKEN=test-token SECURITY_FAIL=1 sign exported || fail "$name" "$(cat "$scratch/out")"
verify exported
[ "$(calls '^security')" = 0 ] || fail "$name" "security ran although the token was exported"
printf 'ok %s\n' "$name"

# The mismatched key goes again; a key someone else put in the agent stays.
name="a different key in 1Password is named and not kept"
empty_agent
SSH_AUTH_SOCK=$SIGNING_SOCKET ssh-add -q "$scratch/hand" 2>/dev/null || fail "$name" "cannot add the hand key"
status=0
TMPDIR=$scratch/tmp OP_KEY=other sign other || status=$?
[ "$status" -ne 0 ] || fail "$name" "signed with a key that is not the declared one"
grep -qF "($(fingerprint "$scratch/other.pub")) is not vars.signing.publicKey ($(fingerprint "$scratch/key.pub"))" \
  "$scratch/out" || fail "$name" "message does not name both keys: $(cat "$scratch/out")"
[ ! -e "$scratch/other.msg.sig" ] || fail "$name" "a signature was written"
[ "$(agent_keys)" = "$(fingerprint "$scratch/hand.pub")" ] ||
  fail "$name" "the agent holds [$(agent_keys)], want only the hand key"
[ -z "$(ls -A "$scratch/tmp")" ] || fail "$name" "left $(ls -A "$scratch/tmp")"
printf 'ok %s\n' "$name"

# When the agent already held 1Password's key, nothing was added and nothing
# is removed, and the message says so instead of naming a key it cannot tell.
name="a mismatched key the agent already held stays"
empty_agent
SSH_AUTH_SOCK=$SIGNING_SOCKET ssh-add -q "$scratch/other" 2>/dev/null || fail "$name" "cannot add the key"
status=0
TMPDIR=$scratch/tmp OP_KEY=other sign held || status=$?
[ "$status" -ne 0 ] || fail "$name" "signed with a key that is not the declared one"
grep -qF "(one the agent already held) is not vars.signing.publicKey" "$scratch/out" ||
  fail "$name" "message does not say so: $(cat "$scratch/out")"
[ "$(agent_keys)" = "$(fingerprint "$scratch/other.pub")" ] ||
  fail "$name" "the agent holds [$(agent_keys)], want the key it held"
[ -z "$(ls -A "$scratch/tmp")" ] || fail "$name" "left $(ls -A "$scratch/tmp")"
printf 'ok %s\n' "$name"

# Without the list from before the load, the wrapper cannot tell its key
# from a hand-added one, so it removes neither and says why.
name="an unreadable key list removes nothing"
empty_agent
SSH_AUTH_SOCK=$SIGNING_SOCKET ssh-add -q "$scratch/hand" 2>/dev/null || fail "$name" "cannot add the hand key"
rm -f "$scratch/lists"
status=0
PATH="$scratch/flaky:$PATH" TMPDIR=$scratch/tmp OP_KEY=other sign unlisted || status=$?
[ "$status" -ne 0 ] || fail "$name" "signed with a key that is not the declared one"
[ "$(cat "$scratch/lists")" = 4 ] || fail "$name" "listed the keys $(cat "$scratch/lists") times, want 4"
grep -qF "(unknown: the agent's keys could not be listed, so none was removed)" "$scratch/out" ||
  fail "$name" "message does not say so: $(cat "$scratch/out")"
want=$(printf '%s\n' "$(fingerprint "$scratch/hand.pub")" "$(fingerprint "$scratch/other.pub")" | sort)
[ "$(agent_keys | sort)" = "$want" ] || fail "$name" "the agent holds [$(agent_keys)], want both keys"
[ -z "$(ls -A "$scratch/tmp")" ] || fail "$name" "left $(ls -A "$scratch/tmp")"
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

# Either side of the pipe can fail: op with a revoked token, whose own error
# reaches the terminal above the wrapper's, or ssh-add with something that is
# not a key. Nothing is signed or loaded.
for cause in revoked garbage; do
  name="the key cannot be loaded ($cause)"
  empty_agent
  status=0
  case $cause in
    revoked) OP_SERVICE_ACCOUNT_TOKEN=revoked sign "$cause" || status=$? ;;
    garbage) OP_KEY=garbage sign "$cause" || status=$? ;;
  esac
  [ "$status" -ne 0 ] || fail "$name" "signed although the key did not load"
  # The failing side's own reason is shown above the wrapper's line.
  case $cause in
    revoked) reason="op: not signed in" ;;
    garbage) reason="Error loading key" ;;
  esac
  grep -qF "$reason" "$scratch/out" || fail "$name" "the reason is hidden: $(cat "$scratch/out")"
  grep -qF "cannot load the signing key from $SIGNING_REF" "$scratch/out" ||
    fail "$name" "message does not name the reference: $(cat "$scratch/out")"
  [ ! -e "$scratch/$cause.msg.sig" ] || fail "$name" "a signature was written"
  [ -z "$(agent_keys)" ] || fail "$name" "the agent holds [$(agent_keys)]"
  printf 'ok %s\n' "$name"
done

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

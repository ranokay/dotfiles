#!/usr/bin/env bash
# git's gpg.ssh.program (ADR 0019). Signs with the key in the dedicated
# signing agent, loading it first from the read-only 1Password service account
# when the agent lacks it. The token comes from OP_SERVICE_ACCOUNT_TOKEN or
# the login Keychain; without one this fails at once and never calls `op`, so
# it can never fall back to the desktop app and wait for Touch ID.
#
# The key stays in the launchd agent until it stops (logout or restart), by
# design: later signatures need neither the network nor another op read.
# Only a private agent, started because none answered, is torn down here.
#
# The Nix wrapper sets SIGNING_SOCKET, SIGNING_KEY (the public key),
# SIGNING_REF (the op:// reference), SIGNING_KEYCHAIN_ITEM and SECURITY, and
# puts op and OpenSSH first on PATH. tests/git-ssh-sign.sh sets them itself.
set -euo pipefail

: "${SIGNING_SOCKET:?}" "${SIGNING_KEY:?}" "${SIGNING_REF:?}" "${SIGNING_KEYCHAIN_ITEM:?}" "${SECURITY:?}"

# Only a signature needs the key. git runs this program for -Y verify,
# find-principals and check-novalidate too (git log --show-signature); those
# go straight to ssh-keygen and never need a token, op or the network.
# git passes the operation first (-Y sign -n git -f key -U file); -Ysign is
# the same option written as one word.
sign=false
previous=
for arg in "$@"; do
  case $arg in
    -Ysign) sign=true ;;
    sign) if [ "$previous" = -Y ]; then sign=true; fi ;;
  esac
  previous=$arg
done
[ "$sign" = true ] || exec ssh-keygen "$@"

export SSH_AUTH_SOCK=$SIGNING_SOCKET
private=
added=

# shellcheck disable=SC2329 # the EXIT trap runs it
cleanup() {
  if [ -n "$added" ]; then rm -f "$added"; fi
  if [ -n "$private" ]; then
    ssh-agent -k >/dev/null 2>&1 || true
    rm -rf "$private"
  fi
}
trap cleanup EXIT

# Read the agent's keys whole: grep -q exiting early would SIGPIPE ssh-add,
# and pipefail would report a held key as missing. Compare type and blob
# exactly; the comment ssh-add prints is not part of the key.
loaded() {
  local keys
  keys=$(ssh-add -L 2>/dev/null) || return 1
  awk -v key="$SIGNING_KEY" '$1 " " $2 == key { found = 1 } END { exit !found }' <<<"$keys"
}

if ! loaded; then
  status=0
  ssh-add -l >/dev/null 2>&1 || status=$?
  if [ "$status" -eq 2 ]; then
    # No agent answers (launchd may be restarting it): a private agent serves
    # this one signature and stops on exit.
    # An explicit template: macOS mktemp -d ignores TMPDIR without one.
    private=$(mktemp -d "${TMPDIR:-/tmp}/git-ssh-sign.XXXXXX")
    # eval would hide a failed start and leave the dead socket in place. -s
    # prints sh assignments; their exported SSH_AGENT_PID is what ssh-agent -k
    # in cleanup stops.
    agent=$(ssh-agent -s -a "$private/agent.sock") || {
      printf 'git-ssh-sign: no agent answers at %s, and a private one did not start\n' "$SIGNING_SOCKET" >&2
      exit 1
    }
    eval "$agent" >/dev/null
  fi

  token=${OP_SERVICE_ACCOUNT_TOKEN:-}
  if [ -z "$token" ]; then
    token=$("$SECURITY" find-generic-password -s "$SIGNING_KEYCHAIN_ITEM" -w 2>/dev/null) || token=
  fi
  if [ -z "$token" ]; then
    printf 'git-ssh-sign: no 1Password service account token: the login Keychain item %s is missing or locked, and OP_SERVICE_ACCOUNT_TOKEN is unset\n' \
      "$SIGNING_KEYCHAIN_ITEM" >&2
    exit 1
  fi

  # The agent's keys before the load: a mismatch below removes only the key
  # this run added, never one another signer or a person put there. Exit 1
  # is an empty agent; anything above leaves the list unknown.
  before_status=0
  before=$(ssh-add -L 2>/dev/null) || before_status=$?
  # The private key goes from op to the agent through a pipe, never to disk.
  # op's own error, such as a revoked token, prints above this line.
  if ! OP_SERVICE_ACCOUNT_TOKEN=$token op read "$SIGNING_REF" | ssh-add -q -; then
    printf 'git-ssh-sign: cannot load the signing key from %s\n' "$SIGNING_REF" >&2
    exit 1
  fi
  # A rotated key in 1Password that vars.signing.publicKey does not name yet
  # loads fine and then fails inside ssh-keygen; say which side disagrees.
  if ! loaded; then
    # The agent now holds at least the loaded key, so this list must succeed.
    after_status=0
    after=$(ssh-add -L 2>/dev/null) || after_status=$?
    if [ "$before_status" -gt 1 ] || [ "$after_status" -ne 0 ]; then
      # Without both lists any key could be another's, so none is removed.
      loaded_fingerprint="unknown: the agent's keys could not be listed, so none was removed"
    else
      # Public keys only; ssh-add -d reads the key to remove from a file.
      added=$(mktemp "${TMPDIR:-/tmp}/git-ssh-sign.XXXXXX")
      awk 'NR == FNR { seen[$0] = 1; next } NF && !seen[$0]' \
        <(printf '%s\n' "$before") <(printf '%s\n' "$after") >"$added"
      if [ -s "$added" ]; then
        loaded_fingerprint=$(ssh-keygen -lf "$added" 2>/dev/null | awk '{ print $2 }') || loaded_fingerprint=
        ssh-add -d "$added" >/dev/null 2>&1 || true
      else
        # ssh-agent replaces a key it already holds, so none was added.
        loaded_fingerprint="one the agent already held"
      fi
    fi
    declared_fingerprint=$(ssh-keygen -lf - <<<"$SIGNING_KEY" 2>/dev/null | awk '{ print $2 }') ||
      declared_fingerprint=
    printf 'git-ssh-sign: the key at %s (%s) is not vars.signing.publicKey (%s)\n' \
      "$SIGNING_REF" "${loaded_fingerprint:-unknown}" "${declared_fingerprint:-unknown}" >&2
    exit 1
  fi
fi

status=0
ssh-keygen "$@" || status=$?
exit "$status"

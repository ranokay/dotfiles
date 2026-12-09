#!/usr/bin/env bash
# `mac update` moves the lock before it applies, so each apply outcome must
# say where the lock stands: activated (0), not activated (1, a declined
# cleanup or no terminal), or a failed apply (2). The ERR trap once turned
# apply's 1 into "task failed with exit 1" and said nothing about the lock.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/update
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

mkdir -p "$work/dotfiles" "$work/bin"
touch "$work/dotfiles/flake.nix"
cat >"$work/bin/nix" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$STUB_DIR/nix"
STUB
cat >"$work/bin/apply" <<'STUB'
#!/usr/bin/env bash
printf 'allow=%s\n' "${usage_allow_cleanup:-}" >>"$STUB_DIR/apply"
exit "$STUB_APPLY_EXIT"
STUB
chmod +x "$work/bin/nix" "$work/bin/apply"

run() { # apply-exit
  : >"$work/apply"
  STUB_DIR=$work STUB_APPLY_EXIT=$1 MAC_FIXTURE=1 MAC_DOTFILES="$work/dotfiles" \
    MAC_NIX="$work/bin/nix" MAC_APPLY="$work/bin/apply" \
    MAC_HOMEBREW_TAPS="$work/no-taps" usage_allow_cleanup=true bash "$task" 2>&1
}

status=0
out=$(run 0) || status=$?
[ "$status" -eq 0 ] || fail activated "exit $status: $out"
grep -q 'flake update' "$work/nix" || fail activated "the lock was not updated"
grep -q 'allow=true' "$work/apply" || fail activated "apply did not see --allow-cleanup"
grep -q 'review and commit it' <<<"$out" || fail activated "no commit hint: $out"

status=0
out=$(run 1) || status=$?
[ "$status" -eq 1 ] || fail declined "exit $status, want 1: $out"
grep -q 'nothing was activated' <<<"$out" || fail declined "does not say the lock is unapplied: $out"
grep -q 'checkout flake.lock' <<<"$out" || fail declined "no discard hint: $out"
if grep -q 'task failed' <<<"$out"; then
  fail declined "reports a decline as an error: $out"
fi

status=0
out=$(run 3) || status=$?
[ "$status" -eq 2 ] || fail failed "exit $status, want 2: $out"
grep -q 'apply failed with exit 3' <<<"$out" || fail failed "does not name the failure: $out"

echo "mac-update: ok"

#!/usr/bin/env bash
# The tap preflight must reject a mutable directory and accept the store link
# activation leaves. MAC_HOMEBREW_TAPS is the guard's test-only path override.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
lib="$here/../mise-tasks/mac/_lib"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

run_guard() { MAC_HOMEBREW_TAPS="$1" bash -c '. "$1"; need_pinned_taps' _ "$lib"; }

fail() {
  printf 'FAIL %s\n' "$1" >&2
  exit 1
}

mkdir "$scratch/mutable"
status=0
out=$(run_guard "$scratch/mutable" 2>&1) || status=$?
[ "$status" -eq 2 ] || fail "a real directory exited $status, want 2"
case "$out" in
  *"mv $scratch/mutable $scratch/mutable.pre-nix"*) ;;
  *) fail "the guard did not print the move command: $out" ;;
esac

mkdir "$scratch/store"
ln -s "$scratch/store" "$scratch/linked"
run_guard "$scratch/linked" || fail "a symlinked Taps directory was rejected"

printf 'ok taps\n'

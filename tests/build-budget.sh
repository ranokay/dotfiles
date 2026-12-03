#!/usr/bin/env bash
# Fixture for scripts/build-budget.sh: exercises the parser and the allowlist
# without a nix build. The closure itself is the CI step, not this test.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
script="$root/scripts/build-budget.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat >"$work/clean" <<'EOF'
these 3 derivations will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
  /nix/store/11111111111111111111111111111111-hm_..zshrc.drv
  /nix/store/22222222222222222222222222222222-activation-ranokay.drv
these 3 paths will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  /nix/store/33333333333333333333333333333333-jq-1.8.2
EOF
MAC_BUILD_BUDGET_LOG="$work/clean" "$script" >/dev/null

cat >"$work/dirty" <<'EOF'
these 2 derivations will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
  /nix/store/44444444444444444444444444444444-openssl-3.5.0.drv
EOF
if MAC_BUILD_BUDGET_LOG="$work/dirty" "$script" 2>"$work/err"; then
  echo "build-budget fixture: an offender passed the budget" >&2
  exit 1
fi
if ! grep -q 'openssl-3.5.0' "$work/err"; then
  echo "build-budget fixture: the offender was not named" >&2
  cat "$work/err" >&2
  exit 1
fi

echo "build-budget fixture: ok"

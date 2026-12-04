#!/usr/bin/env bash
# Fixture for scripts/build-budget.sh: exercises the parser and the allowlist
# without a nix build. The closure itself is the CI step, not this test.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
script="$root/scripts/build-budget.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# expect_status <fixture> <code>: replay a log and require the exact exit code.
# The explicit status keeps `set -e` from aborting on the expected failures.
expect_status() {
  local status=0
  MAC_BUILD_BUDGET_LOG="$work/$1" "$script" >/dev/null 2>"$work/$1.err" || status=$?
  if [ "$status" -ne "$2" ]; then
    echo "build-budget fixture: $1 exited $status, expected $2" >&2
    cat "$work/$1.err" >&2
    exit 1
  fi
}

cat >"$work/clean" <<'EOF'
these 3 derivations will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
  /nix/store/11111111111111111111111111111111-hm_..zshrc.drv
  /nix/store/22222222222222222222222222222222-activation-ranokay.drv
these 3 paths will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  /nix/store/33333333333333333333333333333333-jq-1.8.2
EOF
expect_status clean 0

cat >"$work/dirty" <<'EOF'
these 2 derivations will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
  /nix/store/44444444444444444444444444444444-openssl-3.5.0.drv
EOF
expect_status dirty 1
if ! grep -q 'openssl-3.5.0' "$work/dirty.err"; then
  echo "build-budget fixture: the offender was not named" >&2
  cat "$work/dirty.err" >&2
  exit 1
fi

cat >"$work/singular" <<'EOF'
this derivation will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
EOF
expect_status singular 0

# A reworded heading hides every derivation from the parser: fail closed.
cat >"$work/reworded" <<'EOF'
the following 2 derivations will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
  /nix/store/44444444444444444444444444444444-openssl-3.5.0.drv
EOF
expect_status reworded 2
if ! grep -q 'format changed' "$work/reworded.err"; then
  echo "build-budget fixture: the format change was not reported" >&2
  cat "$work/reworded.err" >&2
  exit 1
fi

# A heading that counts more derivations than it lists no longer parses. The
# next unindented line closes the section, so the mismatch is caught there.
cat >"$work/miscount" <<'EOF'
these 3 derivations will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
  /nix/store/11111111111111111111111111111111-hm_..zshrc.drv
these 1 path will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  /nix/store/33333333333333333333333333333333-jq-1.8.2
EOF
expect_status miscount 2
if [ "$(grep -c 'heading says' "$work/miscount.err")" -ne 1 ]; then
  echo "build-budget fixture: the count mismatch was not reported exactly once" >&2
  cat "$work/miscount.err" >&2
  exit 1
fi

# More paths than the heading promises is the other direction of the mismatch.
cat >"$work/overcount" <<'EOF'
these 2 derivations will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
  /nix/store/11111111111111111111111111111111-hm_..zshrc.drv
  /nix/store/22222222222222222222222222222222-activation-ranokay.drv
EOF
expect_status overcount 2
if ! grep -q 'heading says 2 derivations, parsed 3 paths' "$work/overcount.err"; then
  echo "build-budget fixture: more paths than the heading promises was not a count mismatch" >&2
  cat "$work/overcount.err" >&2
  exit 1
fi

# A derivation under a recognized non-build heading is the format change.
cat >"$work/stray-drv" <<'EOF'
these 1 path will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  '/nix/store/44444444444444444444444444444444-openssl-3.5.0.drv'
EOF
expect_status stray-drv 2
if ! grep -q 'format changed' "$work/stray-drv.err"; then
  echo "build-budget fixture: the misplaced derivation was not a format change" >&2
  cat "$work/stray-drv.err" >&2
  exit 1
fi

# Two paths glued by list punctuation are two paths, not one hidden field.
cat >"$work/glued" <<'EOF'
these 1 path will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  /nix/store/44444444444444444444444444444444-openssl-3.5.0.drv,/nix/store/33333333333333333333333333333333-jq-1.8.2
EOF
expect_status glued 2

# Prose punctuation after a path is trimmed; a path glued to another token is
# not, and must fail closed rather than vanish.
cat >"$work/period" <<'EOF'
these 1 path will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  /nix/store/44444444444444444444444444444444-openssl-3.5.0.drv.
EOF
expect_status period 2

# Under a build heading the dot is trimmed and the path still counts.
cat >"$work/period-built" <<'EOF'
this derivation will be built:
  /nix/store/00000000000000000000000000000000-etc.drv.
EOF
expect_status period-built 0

cat >"$work/quote-glue" <<'EOF'
these 1 path will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  '/nix/store/44444444444444444444444444444444-openssl-3.5.0.drv'/nix/store/33333333333333333333333333333333-jq-1.8.2
EOF
expect_status quote-glue 2

# Quotes around a path under a heading are punctuation, not part of the path.
cat >"$work/quoted" <<'EOF'
these 2 derivations will be built:
  '/nix/store/00000000000000000000000000000000-etc.drv'
  "/nix/store/11111111111111111111111111111111-hm_..zshrc.drv"
EOF
expect_status quoted 0

# A name that merely contains ".drv" is not a derivation, so it passes by.
cat >"$work/suffix" <<'EOF'
these 1 path will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  /nix/store/66666666666666666666666666666666-jq-1.8.2.drvx
EOF
expect_status suffix 0

# Under a build heading it is not a path either, so the count does not match.
cat >"$work/drv-suffix" <<'EOF'
these 2 derivations will be built:
  /nix/store/00000000000000000000000000000000-etc.drv
  /nix/store/66666666666666666666666666666666-jq-1.8.2.drvx
EOF
expect_status drv-suffix 2

# A fully substituted closure fetches paths and builds nothing.
cat >"$work/fetch-only" <<'EOF'
these 2 paths will be fetched (1.0 MiB download, 2.0 MiB unpacked):
  /nix/store/33333333333333333333333333333333-jq-1.8.2
  /nix/store/55555555555555555555555555555555-hello-2.12.3
EOF
expect_status fetch-only 0

echo "build-budget fixture: ok"

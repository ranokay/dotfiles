#!/usr/bin/env bash
# The build budget: fail when the darwin closure would compile anything that is
# not on the allowlist. check.yml runs this before `nix flake check`, so an
# update that would compile outside the build farm fails and names each
# offender instead of quietly burning the macOS runner (ADR 0011).
# MAC_BUILD_BUDGET_LOG replays a saved dry-run for tests/build-budget.sh.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
allowlist="$root/scripts/build-budget.allow"
target=${1:-"$root#darwinConfigurations.mac.system"}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

log=${MAC_BUILD_BUDGET_LOG:-}
if [ -z "$log" ]; then
  log="$work/dry-run"
  if ! nix build "$target" --dry-run --no-link >"$log" 2>&1; then
    cat "$log" >&2
    printf 'build budget: nix build --dry-run failed\n' >&2
    exit 2
  fi
fi

# Nix lists each derivation that has no substitute and would be built, one
# indented store path after the heading; the next unindented line ends it.
awk '
  /^these [0-9]+ derivations will be built:$/ { building = 1; next }
  /^this derivation will be built:$/ { building = 1; next }
  /^[^[:space:]]/ { building = 0 }
  building && $1 ~ /^\/nix\/store\// { print $1 }
' "$log" | sed -E 's|^/nix/store/[a-z0-9]+-||; s|\.drv$||' >"$work/built"

# The allowlist is data: one ERE per line, a trailing # comment says why the
# derivation is trivial. Strip the comments and blank lines.
sed -E 's/[[:space:]]+#.*$//' "$allowlist" | grep -Ev '^[[:space:]]*(#|$)' >"$work/allow"

offenders=()
while IFS= read -r name; do
  [ -n "$name" ] || continue
  grep -Eqf "$work/allow" <<<"$name" || offenders+=("$name")
done <"$work/built"

if [ ${#offenders[@]} -gt 0 ]; then
  printf 'build budget: %s derivation(s) outside the allowlist would compile:\n' \
    "${#offenders[@]}" >&2
  printf '  %s\n' "${offenders[@]}" >&2
  printf 'Wait for the build farm, pin, or drop it (ADR 0011); allowlist only a trivial config artifact.\n' >&2
  exit 1
fi

printf 'build budget: %s derivation(s) checked, all allowlisted\n' "$(wc -l <"$work/built" | tr -d ' ')"

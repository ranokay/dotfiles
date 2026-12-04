#!/usr/bin/env bash
# The build budget: fail when the darwin closure would compile anything that is
# not on the allowlist. check.yml runs this before `nix flake check`, so an
# update that would compile outside the build farm fails and names each
# offender instead of quietly burning the macOS runner (ADR 0011).
# MAC_BUILD_BUDGET_LOG replays a saved dry-run for tests/build-budget.sh.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
allowlist="$root/scripts/build-budget.allow"
target="$root#darwinConfigurations.mac.system"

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
# indented store path after a prose heading; the next unindented line ends it.
# Fail closed when the plan stops looking like this: a derivation path outside
# a recognized heading, or a heading whose count does not match the paths under
# it, means Nix reworded the plan and this parser can no longer see what would
# compile. Exit 2 rather than pass with a partial list. A fully substituted
# closure prints no heading and no derivation path, so it still passes.
if ! awk '
  function format_changed(why) {
    building = 0
    printf "build budget: dry-run format changed: %s\n", why > "/dev/stderr"
    exit 2
  }
  function close_section() {
    if (building && expected != found)
      format_changed(sprintf("heading says %d derivations, parsed %d paths", expected, found))
    building = 0
  }
  function begin_section(count) {
    close_section()
    building = 1; expected = count; found = 0
  }
  function store_path(token,  p, pos) {
    # Start at the first path, not the last: a token may hold two of them.
    pos = index(token, "/nix/store/")
    if (pos == 0) return ""
    p = substr(token, pos)
    # Nix store names use only [A-Za-z0-9+._?=-], but a derivation path never
    # ends with '.', so a trailing dot (and anything outside the set) is prose
    # punctuation around the path, not the path.
    while (p != "" && p ~ /[^A-Za-z0-9+_?=-]$/)
      p = substr(p, 1, length(p) - 1)
    if (p !~ /^\/nix\/store\/.*\.drv$/) {
      # Derivation-looking but unreadable is a format change, never ignorable.
      # A dot after .drv stays allowed because a trailing one was trimmed
      # above; any other non-name character means the token is glued.
      if (p ~ /\.drv[^A-Za-z0-9+._?=-]/) format_changed("unreadable derivation path: " p)
      return ""
    }
    return p
  }
  /^these [0-9]+ derivations will be built:$/ {
    begin_section($2 + 0)
    next
  }
  /^this derivation will be built:$/ {
    begin_section(1)
    next
  }
  /^[^[:space:]]/ { close_section() }
  {
    for (i = 1; i <= NF; i++) {
      # List punctuation can glue a path to its neighbour; split it apart.
      n = split($i, token, /[,"()<>{};:]/)
      for (j = 1; j <= n; j++) {
        path = store_path(token[j])
        if (path == "") continue
        if (!building) format_changed("derivation path outside a \"will be built\" heading: " path)
        found++
        print path
      }
    }
  }
  END { close_section() }
' "$log" | sed -E 's|^/nix/store/[a-z0-9]+-||; s|\.drv$||' >"$work/built"; then
  printf 'build budget: refusing to trust a build plan it cannot parse\n' >&2
  exit 2
fi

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

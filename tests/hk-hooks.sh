#!/usr/bin/env bash
# WA-009's canary: the global git config the pinned hk's
# `hk install --global --mise` writes is the hooks modules/home/git.nix
# declares, with the one change ADR 0009 makes (the profile's hk, not
# `mise x hk`). When an hk update changes what it installs, a key other than
# a hook.hk-* entry included, this fails, naming the difference.
set -euo pipefail

: "${MAC_DECLARED_HOOKS:?set MAC_DECLARED_HOOKS to programs.git.settings.hook as JSON}"
: "${MAC_PROFILE_BIN:?set MAC_PROFILE_BIN to the bin directory the declared hooks name}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL hk-hooks: %s\n' "$1" >&2
  exit 1
}

# Replaces every literal $1 with @bin@ in the lines of $2. A line that
# already holds @bin@ could compare equal by accident, so it fails instead.
as_bin() {
  [ -n "$1" ] || fail "as_bin: empty directory for $2"
  awk -v dir="$1" -v from="$2" '
    index($0, "@bin@") { print "FAIL hk-hooks: " from " already hold @bin@: " $0 > "/dev/stderr"; exit 1 }
    {
      while ((i = index($0, dir)) > 0) $0 = substr($0, 1, i - 1) "@bin@" substr($0, i + length(dir))
      print
    }'
}

command -v hk >/dev/null || fail "no hk on PATH"
mise=$(command -v mise) || fail "no mise on PATH"
mise_dir=$(dirname "$mise")
HOME=$work XDG_CONFIG_HOME=$work/.config hk install --global --mise >"$work/install.log" 2>&1 ||
  fail "hk install --global --mise failed: $(cat "$work/install.log")"

# Everything hk wrote to the global config, as key=value lines.
written=$(HOME=$work XDG_CONFIG_HOME=$work/.config git config --global --list) ||
  fail "hk install --global --mise wrote no global git config"
others=$(awk '!/^hook\.hk-[^.]+\.(event|command)=/' <<<"$written")
[ -z "$others" ] || fail "hk install --global --mise also writes what modules/home/git.nix lacks (WA-009):
$others"

# One line per hook: name, event and command, with the bin directory as @bin@.
installed=$(sed -E 's/^hook\.([^.]+)\.(event|command)=/\1 \2 /' <<<"$written" |
  as_bin "$mise_dir" "the hooks hk writes" |
  sed 's| @bin@/mise x hk -- hk run | @bin@/mise x -- @bin@/hk run |' | sort)
[ -n "$installed" ] || fail "hk install --global --mise wrote no hook.hk-* entries"

declared=$(jq -r 'to_entries[] | "\(.key) event \(.value.event)", "\(.key) command \(.value.command)"' \
  <<<"$MAC_DECLARED_HOOKS" | as_bin "$MAC_PROFILE_BIN" "the declared hooks" | sort)

if [ "$installed" != "$declared" ]; then
  fail "hk's global hooks changed; update modules/home/git.nix (WA-009):
$(diff <(printf '%s\n' "$declared") <(printf '%s\n' "$installed") | sed 's/^</declared:/; s/^>/hk now: /' | grep -E '^(declared|hk now):')"
fi
printf 'ok hk-hooks: %s\n' "$(printf '%s\n' "$installed" | awk '$2 == "event" { print $3 }' | tr '\n' ' ')"

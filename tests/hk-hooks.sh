#!/usr/bin/env bash
# WA-009's canary: the global git hooks modules/home/git.nix declares are
# what the pinned hk's `hk install --global --mise` writes, with the one
# change ADR 0009 makes (the profile's hk, not `mise x hk`). When an hk
# update changes the hooks it installs, this fails, naming the difference.
set -euo pipefail

: "${MAC_DECLARED_HOOKS:?set MAC_DECLARED_HOOKS to programs.git.settings.hook as JSON}"
: "${MAC_PROFILE_BIN:?set MAC_PROFILE_BIN to the profile bin directory the hooks name}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL hk-hooks: %s\n' "$1" >&2
  exit 1
}

# Replaces every literal $1 with BIN.
as_bin() {
  awk -v dir="$1" '{
    while ((i = index($0, dir)) > 0) $0 = substr($0, 1, i - 1) "BIN" substr($0, i + length(dir))
    print
  }'
}

mise_dir=$(dirname "$(command -v mise)") || fail "no mise on PATH"
HOME=$work XDG_CONFIG_HOME=$work/.config hk install --global --mise >"$work/install.log" 2>&1 ||
  fail "hk install --global --mise failed: $(cat "$work/install.log")"

# One line per hook: name, event and command, with the bin directory as BIN.
installed=$(HOME=$work XDG_CONFIG_HOME=$work/.config git config --global --get-regexp '^hook\.hk-' |
  sed -E 's/^hook\.([^.]+)\.(event|command) /\1 \2 /' |
  as_bin "$mise_dir" |
  sed 's| BIN/mise x hk -- hk run | BIN/mise x -- BIN/hk run |' | sort)
[ -n "$installed" ] || fail "hk install --global --mise wrote no hook.hk-* entries"

declared=$(jq -r 'to_entries[] | "\(.key) event \(.value.event)", "\(.key) command \(.value.command)"' \
  <<<"$MAC_DECLARED_HOOKS" | as_bin "$MAC_PROFILE_BIN" | sort)

if [ "$installed" != "$declared" ]; then
  fail "hk's global hooks changed; update modules/home/git.nix (WA-009):
$(diff <(printf '%s\n' "$declared") <(printf '%s\n' "$installed") | sed 's/^</declared:/; s/^>/hk now: /' | grep -E '^(declared|hk now):')"
fi
printf 'ok hk-hooks: %s\n' "$(printf '%s\n' "$installed" | awk '$2 == "event" { print $3 }' | tr '\n' ' ')"

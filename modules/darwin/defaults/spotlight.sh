#!/usr/bin/env bash
# Apply the Spotlight exclusions and record the measured result for
# `mac doctor`. This runs as root from nix-darwin's postActivation.
#
# /nix is its own APFS volume, and `man mdutil` says -i sets the indexing
# status for the given volumes. ~/Developer is a folder, which mdutil cannot
# exclude: mdutil resolves a path to its containing volume, so using it on a
# folder would turn indexing off for all of /System/Volumes/Data. Spotlight's
# folder exclusion is the privacy list, the Exclusions array in the data
# volume's VolumeConfiguration.plist (Apple's macOS 27 guide: System Settings >
# Spotlight > Search Privacy). mds reads that list at startup, so restart it
# only when the list changed. Full Disk Access is the user's decision: a TCC
# denial is recorded as failed, never bypassed here.
set -euo pipefail

if (($# < 2)); then
  printf 'usage: %s <generation> <path>...\n' "$0" >&2
  exit 2
fi

generation=$1
shift
jq=${JQ:?JQ must name a jq binary}
status=/var/db/mac/spotlight.json
plist=/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist
pb=/usr/libexec/PlistBuddy
records=$(mktemp)
tmp=
trap 'rm -f "$records" "$tmp"' EXIT

install -d -m 0755 -o root -g wheel /var/db/mac

changed=false

is_volume() {
  local path=$1 mount
  mount=$(df -P "$path" 2>/dev/null | awk 'NR == 2 { print $NF }') || return 1
  [ "$mount" = "$path" ]
}

apply_volume() {
  local path=$1
  if ! /usr/bin/mdutil -i off "$path" >/dev/null 2>&1; then
    printf 'warning: mdutil -i off %s failed\n' "$path" >&2
  fi
}

apply_folder() {
  local path=$1 out
  [ -f "$plist" ] || return
  if ! "$pb" -c "Print :Exclusions" "$plist" >/dev/null 2>&1; then
    if ! out=$("$pb" -c "Add :Exclusions array" "$plist" 2>&1); then
      printf 'warning: cannot add Exclusions to %s: %s\n' "$plist" "$out" >&2
      return
    fi
  fi
  if "$pb" -c "Print :Exclusions" "$plist" 2>/dev/null | grep -qxF "    $path"; then
    return
  fi
  if out=$("$pb" -c "Add :Exclusions: string $path" "$plist" 2>&1); then
    changed=true
  else
    printf 'warning: cannot add %s to %s: %s\n' "$path" "$plist" "$out" >&2
  fi
}

record() {
  local path=$1 state=$2 detail=$3
  # shellcheck disable=SC2016 # jq variables, not shell
  "$jq" -cn --arg path "$path" --arg state "$state" --arg detail "$detail" \
    '{path: $path, state: $state, detail: $detail}' >>"$records"
}

measure_volume() {
  local path=$1 out
  if out=$(/usr/bin/mdutil -s "$path" 2>&1) && grep -q "Indexing disabled" <<<"$out"; then
    record "$path" off "mdutil -s: indexing disabled"
  elif grep -q "Indexing enabled" <<<"$out"; then
    record "$path" on "mdutil -s: indexing enabled"
  else
    record "$path" failed "mdutil -s: ${out//$'\n'/ }"
  fi
}

measure_folder() {
  local path=$1 out
  if ! out=$("$pb" -c "Print :Exclusions" "$plist" 2>&1); then
    record "$path" failed "privacy list unreadable: ${out//$'\n'/ }"
  elif grep -qxF "    $path" <<<"$out"; then
    record "$path" off "Spotlight privacy list"
  else
    record "$path" on "not in the Spotlight privacy list"
  fi
}

paths=("$@")
for path in "${paths[@]}"; do
  if is_volume "$path"; then
    apply_volume "$path"
  else
    apply_folder "$path"
  fi
done

if [ "$changed" = true ]; then
  /usr/bin/killall mds >/dev/null 2>&1 || true
  sleep 2
fi

for path in "${paths[@]}"; do
  if is_volume "$path"; then
    measure_volume "$path"
  else
    measure_folder "$path"
  fi
done

tmp=$(mktemp /var/db/mac/spotlight.XXXXXX)
# shellcheck disable=SC2016 # jq variables, not shell
"$jq" -s --arg generation "$generation" --arg writtenAt "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
  {
    version: 1,
    generation: $generation,
    writtenAt: $writtenAt,
    paths: (map({ key: .path, value: { state: .state, detail: .detail } }) | from_entries)
  }
' "$records" >"$tmp"
chmod 0644 "$tmp"
mv "$tmp" "$status"
printf 'spotlight: recorded %s\n' "$status" >&2

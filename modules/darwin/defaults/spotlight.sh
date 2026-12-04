#!/usr/bin/env bash
# Apply the Spotlight exclusions and record the measured result for
# `mac doctor`. This runs as root from nix-darwin's postActivation.
#
# /nix is its own APFS volume, and `man mdutil` says -i sets the indexing
# status for the given volumes. ~/Developer is a folder, which mdutil cannot
# exclude: mdutil resolves a path to its containing volume, so using it on a
# folder would turn indexing off for all of /System/Volumes/Data. Spotlight's
# folder exclusion is the privacy list, the Exclusions array in the data
# volume's VolumeConfiguration.plist. `mdutil -P` dumps this file and the
# Apple macOS 27 guide exposes the list as System Settings > Spotlight >
# Search Privacy; ADR 0017 names the scripts that edit Exclusions and restart
# mds. `plutil` reads the array without depending on PlistBuddy's display
# format. mds reads the list at startup, so restart it only when the list
# changed. Full Disk Access is the user's decision: a TCC denial is recorded as
# failed, never bypassed here.
set -euo pipefail

if (($# < 3)); then
  printf 'usage: %s <generation> <status> <path>...\n' "$0" >&2
  exit 2
fi

generation=$1
status=$2
shift 2
status_dir=$(dirname "$status")
jq=${JQ:?JQ must name a jq binary}
plist=/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist
pb=/usr/libexec/PlistBuddy
records=$(mktemp)
tmp=
trap 'rm -f "$records" "$tmp"' EXIT

install -d -m 0755 -o root -g wheel "$status_dir" 2>/dev/null || {
  printf 'warning: cannot create %s\n' "$status_dir" >&2
}

changed=false
apply_error=

is_volume() {
  local path=$1 mount
  mount=$(df -P "$path" 2>/dev/null | awk 'NR == 2 { print $NF }') || return 1
  [ "$mount" = "$path" ]
}

apply_volume() {
  local path=$1 out
  if ! out=$(/usr/bin/mdutil -i off "$path" 2>&1); then
    apply_error="mdutil -i off: ${out//$'\n'/ }"
    return 1
  fi
}

apply_folder() {
  local path=$1 out
  if [ ! -f "$plist" ]; then
    apply_error="no $plist"
    return 1
  fi
  if ! out=$(/usr/bin/plutil -extract Exclusions json -o - "$plist" 2>&1); then
    if ! out=$("$pb" -c "Add :Exclusions array" "$plist" 2>&1); then
      apply_error="cannot add Exclusions to $plist: ${out//$'\n'/ }"
      return 1
    fi
  fi
  # shellcheck disable=SC2016 # jq variables, not shell
  if "$jq" -e --arg path "$path" 'index($path) != null' <<<"$out" >/dev/null 2>&1; then
    return 0
  fi
  if out=$("$pb" -c "Add :Exclusions: string $path" "$plist" 2>&1); then
    changed=true
  else
    apply_error="cannot add $path to $plist: ${out//$'\n'/ }"
    return 1
  fi
}

record() {
  local path=$1 state=$2 detail=$3
  # shellcheck disable=SC2016 # jq variables, not shell
  "$jq" -cn --arg path "$path" --arg state "$state" --arg detail "$detail" \
    '{path: $path, state: $state, detail: $detail}' >>"$records"
}

fail_path() {
  local path=$1 error=$2
  failed_paths+=("$path")
  failed_errors+=("$error")
  printf 'warning: %s: %s\n' "$path" "$error" >&2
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
  # shellcheck disable=SC2016 # jq variables, not shell
  if ! out=$(/usr/bin/plutil -extract Exclusions json -o - "$plist" 2>&1); then
    record "$path" failed "privacy list unreadable: ${out//$'\n'/ }"
  elif "$jq" -e --arg path "$path" 'index($path) != null' <<<"$out" >/dev/null 2>&1; then
    record "$path" off "Spotlight privacy list"
  else
    record "$path" on "not in the Spotlight privacy list"
  fi
}

paths=("$@")
kinds=()
for path in "${paths[@]}"; do
  if is_volume "$path"; then
    kinds+=(volume)
  else
    kinds+=(folder)
  fi
done

failed_paths=()
failed_errors=()
for i in "${!paths[@]}"; do
  path=${paths[$i]}
  if [ "${kinds[$i]}" = volume ]; then
    if ! apply_volume "$path"; then
      fail_path "$path" "$apply_error"
    fi
  else
    if ! apply_folder "$path"; then
      fail_path "$path" "$apply_error"
    fi
  fi
done

if [ "$changed" = true ]; then
  /usr/bin/killall mds >/dev/null 2>&1 || true
  sleep 2
fi

for i in "${!paths[@]}"; do
  path=${paths[$i]}
  failed=false
  if [ ${#failed_paths[@]} -gt 0 ]; then
    for j in "${!failed_paths[@]}"; do
      if [ "${failed_paths[$j]}" = "$path" ]; then
        record "$path" failed "${failed_errors[$j]}"
        failed=true
        break
      fi
    done
  fi
  [ "$failed" = true ] && continue
  if [ "${kinds[$i]}" = volume ]; then
    measure_volume "$path"
  else
    measure_folder "$path"
  fi
done

# The exclusions are already applied; a failed status write must not fail the
# switch. Doctor warns when the file is missing.
# shellcheck disable=SC2016 # jq variables, not shell
if tmp=$(mktemp "$status_dir/spotlight.XXXXXX") \
  && "$jq" -s --arg generation "$generation" --arg writtenAt "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    {
      version: 1,
      generation: $generation,
      writtenAt: $writtenAt,
      paths: (map({ key: .path, value: { state: .state, detail: .detail } }) | from_entries)
    }
  ' "$records" >"$tmp" \
  && chmod 0644 "$tmp" \
  && mv "$tmp" "$status"; then
  printf 'spotlight: recorded %s\n' "$status" >&2
else
  printf 'warning: cannot write %s; doctor will report a missing or stale status\n' "$status" >&2
fi

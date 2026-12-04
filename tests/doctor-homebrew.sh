#!/usr/bin/env bash
# The Homebrew doctor rows. Every declared App Store id must be in `mas list`,
# and the Taps link must point at the store path the activated generation's
# setup script writes. The fixtures drive the doctor task through
# MAC_FIXTURE_ONLY, so neither Homebrew nor an App Store sign-in is needed.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

export MAC_EXPECTED="$scratch/expected.json"
export MAC_HOMEBREW_TAPS="$scratch/taps"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

taps_env="$scratch/taps-env"
old_env="$scratch/old-taps-env"
setup="$scratch/setup-homebrew"
mkdir -p "$taps_env" "$old_env"

write_expected() { # setup script path masApps JSON
  jq -n --arg setup "$1" --argjson masApps "$2" '{
    version: 1,
    defaults: [],
    casks: [],
    launchd: [],
    manualBinaries: [],
    spotlight: [],
    spotlightStatus: "",
    path: {allowed: [], nixDirs: [], nixPrefixes: []},
    budgets: {
      zshStartupMs: 1,
      maxGenerations: 1,
      keepGenerations: 1,
      generationAgeDays: 1,
      installerAgeDays: 1
    },
    nix: {determinateVersion: "0.0.0"},
    homebrew: {cleanup: "zap", masApps: $masApps, setup: $setup}
  }' >"$MAC_EXPECTED"
}

write_setup() { # file target
  if [ -n "$2" ]; then
    # The literal $HOMEBREW_LIBRARY is what the real setup script contains.
    # shellcheck disable=SC2016
    printf '/bin/ln -shf "%s" "$HOMEBREW_LIBRARY/Taps"\n' "$2" >"$1"
  else
    printf '# no Taps line\n' >"$1"
  fi
}

# `mas` prints $MAC_MAS_LIST; the failing copy exits 1 the way a signed-out
# or broken mas does. MAC_MAS is doctor's fixture override.
mas="$scratch/mas"
# shellcheck disable=SC2016
printf '#!/usr/bin/env bash\ncat "$MAC_MAS_LIST"\n' >"$mas"
mas_failing="$scratch/mas-failing"
printf '#!/usr/bin/env bash\nexit 1\n' >"$mas_failing"
chmod +x "$mas" "$mas_failing"

doctor_row() { # name check want pattern
  local name=$1 check=$2 want=$3 pattern=$4 out code=0 state detail
  out=$(env usage_json=true MAC_FIXTURE=1 MAC_FIXTURE_ONLY="$check" \
    MAC_EXPECTED="$MAC_EXPECTED" MAC_HOMEBREW_TAPS="$MAC_HOMEBREW_TAPS" \
    MAC_MAS="${MAC_MAS:-}" MAC_MAS_LIST="${MAC_MAS_LIST:-}" \
    bash "$here/../mise-tasks/mac/doctor") || code=$?
  state=$(printf '%s\n' "$out" | jq -r --arg id "$check" '.[] | select(.id == $id) | .status')
  detail=$(printf '%s\n' "$out" | jq -r --arg id "$check" '.[] | select(.id == $id) | .detail')
  [ "$state" = "$want" ] || fail "$name" "state [$state], want [$want] ($out)"
  case "$detail" in
    *"$pattern"*) ;;
    *) fail "$name" "detail [$detail] lacks [$pattern]" ;;
  esac
  if [ "$want" = ok ]; then
    [ "$code" -eq 0 ] || fail "$name" "exit $code, want 0"
  else
    [ "$code" -eq 1 ] || fail "$name" "exit $code, want 1"
  fi
  printf 'ok %s\n' "$name"
}

# --- mas ---

write_expected "$setup" '{"One": 1111111111, "Two Beta": 2222222222}'
export MAC_MAS="$mas"

# The display names differ from the declaration on purpose: the id is the
# identity, so a renamed app is still installed.
printf ' 1111111111  One Renamed  (9.9)\n 2222222222  Two Beta     (2.0)\n' >"$scratch/mas-all"
export MAC_MAS_LIST="$scratch/mas-all"
doctor_row "all apps installed" mas ok "all 2 declared App Store apps are installed"

printf ' 1111111111  One Renamed  (9.9)\n' >"$scratch/mas-missing"
export MAC_MAS_LIST="$scratch/mas-missing"
doctor_row "one app missing" mas warn "Two Beta (2222222222)"

export MAC_MAS="$mas_failing"
doctor_row "mas list fails" mas unknown "mas list at $mas_failing failed"

export MAC_MAS="$scratch/no-such-mas"
doctor_row "mas missing" mas unknown "not executable"

export MAC_MAS="$mas"
write_expected "$setup" '{}'
doctor_row "no declarations" mas ok "no App Store apps are declared"
write_expected "$setup" '{"One": 1111111111, "Two Beta": 2222222222}'

# --- taps ---

write_setup "$setup" "$taps_env"
ln -s "$taps_env" "$MAC_HOMEBREW_TAPS"
doctor_row "expected target" taps ok "the activated generation writes the same"

rm "$MAC_HOMEBREW_TAPS"
ln -s "$old_env" "$MAC_HOMEBREW_TAPS"
doctor_row "stale target" taps warn "the activated generation writes $taps_env"

rm "$MAC_HOMEBREW_TAPS"
ln -s "$taps_env" "$MAC_HOMEBREW_TAPS"
write_setup "$setup" ""
doctor_row "setup without a Taps line" taps unknown "writes no Taps target"

jq '.homebrew.setup = "/nonexistent/setup-homebrew"' "$MAC_EXPECTED" >"$scratch/next.json"
mv "$scratch/next.json" "$MAC_EXPECTED"
doctor_row "setup script missing" taps unknown "is missing"

jq '.homebrew.setup = ""' "$MAC_EXPECTED" >"$scratch/next.json"
mv "$scratch/next.json" "$MAC_EXPECTED"
doctor_row "no setup in expectations" taps unknown "do not name the Homebrew setup script"
write_expected "$setup" '{"One": 1111111111, "Two Beta": 2222222222}'

rm "$MAC_HOMEBREW_TAPS"
mkdir "$MAC_HOMEBREW_TAPS"
doctor_row "mutable taps" taps warn "mutable checkouts"

rmdir "$MAC_HOMEBREW_TAPS"
doctor_row "no taps directory" taps unknown "no Homebrew taps"

printf 'ok doctor homebrew\n'

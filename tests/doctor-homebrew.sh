#!/usr/bin/env bash
# The Homebrew doctor rows. Every declared App Store id must be in `mas list`,
# and the Taps link must point at the store path the expectations' setup
# script writes. The fixtures start from the generated expected.json and drive
# the doctor task through MAC_FIXTURE_ONLY, so neither Homebrew nor an App
# Store sign-in is needed.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d)
# The brew doctor runs; a plain variable each row passes, so a stub is never
# left exported. No brew until the brew rows.
brew=$scratch/no-brew
trap 'rm -rf "$scratch"' EXIT

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
export MAC_EXPECTED="$scratch/expected.json"
export MAC_HOMEBREW_TAPS="$scratch/taps"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

# The Nix side must name the script activation runs; a rename or an empty
# field there would otherwise only surface on the real machine.
jq -e '.homebrew.setupScript | test("^/nix/store/[a-z0-9]+-setup-homebrew$")' \
  "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "generated expectations" "homebrew.setupScript is not a setup-homebrew store path: $(jq -r '.homebrew.setupScript // "missing"' "$MAC_GENERATED_EXPECTED")"

taps_env="$scratch/taps-env"
old_env="$scratch/old-taps-env"
script="$scratch/setup-homebrew"
mkdir -p "$taps_env" "$old_env"

write_expected() { # setup script path masApps JSON
  jq --arg setup "$1" --argjson masApps "$2" \
    '.homebrew.setupScript = $setup | .homebrew.masApps = $masApps' \
    "$MAC_GENERATED_EXPECTED" >"$MAC_EXPECTED"
}

write_script() { # file target
  if [ -n "$2" ]; then
    # The literal $HOMEBREW_LIBRARY is what the real setup script contains.
    # shellcheck disable=SC2016
    printf '/bin/ln -shf "%s" "$HOMEBREW_LIBRARY/Taps"\n' "$2" >"$1"
  else
    printf '# no Taps line\n' >"$1"
  fi
}

write_activate() { # bin directory file
  printf "PATH=\"%s\" HOMEBREW_NO_UPDATE=1 brew bundle --file='/Brewfile'\n" "$1" >"$2"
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
    MAC_RUNNING_SYSTEM="${MAC_RUNNING_SYSTEM:-}" MAC_BREW="$brew" \
    STUB_CASKS="${STUB_CASKS:-}" STUB_LEAVES="${STUB_LEAVES:-}" STUB_BREW_FAILS="${STUB_BREW_FAILS:-}" \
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

write_expected "$script" '{"One": 1111111111, "Two Beta": 2222222222}'
export MAC_MAS="$mas"

# The display names differ from the declaration on purpose: the id is the
# identity, so a renamed app is still installed. The third id is undeclared
# and must not be reported: removals stay `mac diff`'s job.
printf ' 1111111111  One Renamed  (9.9)\n 2222222222  Two Beta     (2.0)\n 3333333333  Undeclared   (1.0)\n' >"$scratch/mas-all"
export MAC_MAS_LIST="$scratch/mas-all"
doctor_row "all apps installed" mas ok "all 2 declared App Store apps are installed"

printf ' 1111111111  One Renamed  (9.9)\n' >"$scratch/mas-missing"
export MAC_MAS_LIST="$scratch/mas-missing"
doctor_row "one app missing" mas fail "Two Beta (2222222222)"

export MAC_MAS="$mas_failing"
doctor_row "mas list fails" mas unknown "mas list at $mas_failing failed"

export MAC_MAS="$scratch/no-such-mas"
doctor_row "mas missing" mas fail "not executable"

export MAC_MAS="$mas"
write_expected "$script" '{}'
doctor_row "no declarations" mas ok "no App Store apps are declared"
export MAC_MAS="$scratch/no-such-mas"
doctor_row "no declarations, no mas" mas fail "not executable"
write_expected "$script" '{"One": 1111111111, "Two Beta": 2222222222}'

# Without MAC_MAS, doctor reads the mas the running generation's bundle line
# names; an activate script with no such line is unknown, never ok.
unset MAC_MAS
mkdir -p "$scratch/mas-bin" "$scratch/system"
ln -s "$mas" "$scratch/mas-bin/mas"
write_activate "$scratch/mas-bin" "$scratch/system/activate"
export MAC_RUNNING_SYSTEM="$scratch/system"
export MAC_MAS_LIST="$scratch/mas-all"
doctor_row "mas from the running generation" mas ok "all 2 declared App Store apps are installed"

# A bundle line whose PATH holds no mas is unknown, not a pass.
mkdir -p "$scratch/empty-bin" "$scratch/system-no-mas"
write_activate "$scratch/empty-bin" "$scratch/system-no-mas/activate"
export MAC_RUNNING_SYSTEM="$scratch/system-no-mas"
doctor_row "running generation has no mas" mas unknown "has no mas"

mkdir "$scratch/system-empty"
printf 'echo no bundle\n' >"$scratch/system-empty/activate"
export MAC_RUNNING_SYSTEM="$scratch/system-empty"
doctor_row "running generation names no bundle line" mas unknown "has no mas"
unset MAC_RUNNING_SYSTEM
export MAC_MAS="$mas"

# A malformed masApps is a configuration error (2) with the "run mac apply"
# instruction, not a jq error halfway through the row.
jq '.homebrew.masApps = []' "$MAC_EXPECTED" >"$scratch/next.json"
mv "$scratch/next.json" "$MAC_EXPECTED"
code=0
out=$(env MAC_FIXTURE=1 MAC_FIXTURE_ONLY=mas MAC_EXPECTED="$MAC_EXPECTED" \
  bash "$here/../mise-tasks/mac/doctor" 2>&1) || code=$?
[ "$code" -eq 2 ] || fail "malformed masApps" "exit $code, want 2 ($out)"
case "$out" in
  *"incomplete"*) ;;
  *) fail "malformed masApps" "output lacks the incomplete instruction: $out" ;;
esac
printf 'ok malformed masApps\n'
write_expected "$script" '{"One": 1111111111, "Two Beta": 2222222222}'

# --- taps ---

write_script "$script" "$taps_env"
ln -s "$taps_env" "$MAC_HOMEBREW_TAPS"
doctor_row "expected target" taps ok "matching homebrew.setupScript"

rm "$MAC_HOMEBREW_TAPS"
ln -s "$old_env" "$MAC_HOMEBREW_TAPS"
doctor_row "stale target" taps warn "homebrew.setupScript writes $taps_env"

rm "$MAC_HOMEBREW_TAPS"
ln -s "$taps_env" "$MAC_HOMEBREW_TAPS"
write_script "$script" ""
doctor_row "script without a Taps line" taps unknown "writes no Taps target"

write_script "$script" "$taps_env"
# Root reads a 000 file anyway, so the unreadable case only means something
# for the ordinary user the task runs as.
if [ "$(id -u)" -ne 0 ]; then
  chmod 000 "$script"
  doctor_row "unreadable script" taps unknown "is unreadable"
  chmod 644 "$script"
fi

jq '.homebrew.setupScript = "/nonexistent/setup-homebrew"' "$MAC_EXPECTED" >"$scratch/next.json"
mv "$scratch/next.json" "$MAC_EXPECTED"
doctor_row "setup script missing" taps unknown "is missing"

jq '.homebrew.setupScript = ""' "$MAC_EXPECTED" >"$scratch/next.json"
mv "$scratch/next.json" "$MAC_EXPECTED"
doctor_row "no setup script in expectations" taps unknown "no homebrew.setupScript"
write_expected "$script" '{"One": 1111111111, "Two Beta": 2222222222}'

rm "$MAC_HOMEBREW_TAPS"
mkdir "$MAC_HOMEBREW_TAPS"
doctor_row "mutable taps" taps fail "mutable checkouts"

rmdir "$MAC_HOMEBREW_TAPS"
doctor_row "no taps directory" taps unknown "no Homebrew taps"

# --- brew ---

# The stub lists $STUB_CASKS as installed casks and $STUB_LEAVES as formula
# leaves, one word each. A missing brew or a missing declared cask is broken
# (fail); formula leaves are clutter (warn).
cat >"$scratch/brew" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "list --cask") [ "$STUB_BREW_FAILS" != list ] || exit 1; printf '%s\n' $STUB_CASKS ;;
  leaves) [ "$STUB_BREW_FAILS" != leaves ] || exit 1; printf '%s\n' $STUB_LEAVES ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$scratch/brew"
write_expected "$script" '{}'
doctor_row "brew missing" brew fail "brew missing at $scratch/no-brew"

brew=$scratch/brew
all_casks=$(jq -r '.casks[]' "$MAC_EXPECTED" | sort -u | paste -sd ' ' -)
first_cask=$(jq -r '.casks[0]' "$MAC_EXPECTED")
case "$first_cask" in
  "" | null) fail "fixture" "the generated expectations declare no casks" ;;
esac
[ "$(jq -r '.homebrew.cleanup' "$MAC_EXPECTED")" = zap ] ||
  fail "fixture" "the generated expectations do not declare zap cleanup"
STUB_CASKS=$all_casks doctor_row "every cask, no leaves" brew ok "every declared cask is installed"
STUB_CASKS='' doctor_row "no cask installed" brew fail "missing casks: $all_casks; run mac apply"
STUB_CASKS=$all_casks STUB_LEAVES="foo bar" doctor_row "formula leaves" brew warn \
  "2 formula leaf(s): bar foo; run mac apply, whose cleanup uninstalls them"
jq '.homebrew.cleanup = "none"' "$MAC_EXPECTED" >"$scratch/next.json"
mv "$scratch/next.json" "$MAC_EXPECTED"
STUB_CASKS=$all_casks STUB_LEAVES=foo doctor_row "formula leaves without zap" brew warn \
  "1 formula leaf(s): foo; brew uninstall them"
jq 'del(.homebrew.cleanup)' "$MAC_EXPECTED" >"$scratch/next.json"
mv "$scratch/next.json" "$MAC_EXPECTED"
STUB_CASKS=$all_casks STUB_LEAVES=foo doctor_row "formula leaves, cleanup not recorded" brew warn \
  "1 formula leaf(s): foo; brew uninstall them"
write_expected "$script" '{}'
STUB_CASKS=$(tr ' ' '\n' <<<"$all_casks" | grep -vx "$first_cask" | paste -sd ' ' -) STUB_LEAVES=foo \
  doctor_row "a cask missing" brew fail "missing casks: $first_cask; 1 formula leaf(s); run mac apply"
STUB_CASKS=$all_casks STUB_BREW_FAILS=list doctor_row "brew list fails" brew unknown "brew list --cask failed"
STUB_CASKS=$all_casks STUB_BREW_FAILS=leaves doctor_row "brew leaves fails" brew unknown "brew leaves failed"
brew=$scratch/no-brew

printf 'ok doctor homebrew\n'

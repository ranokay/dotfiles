#!/usr/bin/env bash
# Fixtures for the Homebrew removal check shared by diff, apply and rollback.
# The cleanup mode and removal sets belong to a system closure's activate
# script ([#34]); fake closures plus a canned brew and mas drive the policy
# without Homebrew, sudo or activation.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
lib="$here/../mise-tasks/mac/_lib"
task_dir="$here/../mise-tasks/mac"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s\n' "$1" >&2
  exit 1
}

mkdir -p "$work/brew" "$work/mas-ok" "$work/mas-fail"

cat >"$work/brew/brew" <<'EOF'
#!/usr/bin/env bash
# Canned `brew bundle cleanup` dry run, picked by a marker in the Brewfile.
# A failed mas list never reaches brew because cleanup_sets reads it first.
file=
for arg in "$@"; do
  case $arg in --file=*) file=${arg#--file=} ;; esac
done
marker=$(sed -n 's/^# case: //p' "$file" | head -n 1)
case $marker in
  empty) exit 0 ;;
  removals)
    cask=$(sed -n 's/^cask "\(.*\)"$/\1/p' "$file" | head -n 1)
    printf 'Would uninstall casks:\n%s\nWould untap:\nsome/tap\n' "$cask"
    printf 'Run `brew bundle cleanup --force` to make these changes.\n'
    exit 1
    ;;
  formulae)
    printf 'Would uninstall formulae:\nfoo\n'
    printf 'Run `brew bundle cleanup --force` to make these changes.\n'
    exit 1
    ;;
  taps)
    printf 'Would untap:\nsome/tap\n'
    printf 'Run `brew bundle cleanup --force` to make these changes.\n'
    exit 1
    ;;
  mixed)
    cask=$(sed -n 's/^cask "\(.*\)"$/\1/p' "$file" | head -n 1)
    printf 'Would uninstall casks:\n%s\n' "$cask"
    printf 'Would uninstall formulae:\nfoo\n'
    printf 'Would untap:\nsome/tap\n'
    printf 'Would uninstall Mac App Store apps:\nIgnored Store App (9999999999)\n'
    printf 'Run `brew bundle cleanup --force` to make these changes.\n'
    exit 1
    ;;
  unexpected)
    printf 'Would uninstall npm Packages:\nnpm-tool\n'
    printf 'Run `brew bundle cleanup --force` to make these changes.\n'
    exit 1
    ;;
  large-unexpected | large-formulae)
    case $marker in
      large-unexpected) printf 'Would uninstall npm Packages:\n' ;;
      *) printf 'Would uninstall formulae:\n' ;;
    esac
    # More than the 64 KiB pipe buffer, so a reader that exits early would
    # break the writer under pipefail
    # ([#37](https://github.com/ranokay/dotfiles/issues/37)).
    for ((i = 0; i < 10000; i++)); do
      printf 'pkg-%s\n' "$i"
    done
    printf 'Run `brew bundle cleanup --force` to make these changes.\n'
    exit 1
    ;;
  *)
    printf 'Error: fake brew cannot read %s\n' "$file" >&2
    exit 1
    ;;
esac
EOF
cat >"$work/mas-ok/mas" <<'EOF'
#!/usr/bin/env bash
case ${1:-} in
  list) printf ' 1111111111  One        (1.0)\n 3333333333  Three Beta   (2.0)\n' ;;
  *) exit 1 ;;
esac
EOF
cat >"$work/mas-fail/mas" <<'EOF'
#!/usr/bin/env bash
printf 'mas: not signed in\n' >&2
exit 1
EOF
chmod +x "$work/brew/brew" "$work/mas-ok/mas" "$work/mas-fail/mas"

export MAC_BREW="$work/brew/brew"

write_activate() { # closure, mas bin dir (empty for none), flags
  local dir=$1 path_dir=$2 flags=$3 prefix=
  [ -z "$path_dir" ] || prefix=$path_dir:
  printf 'echo >&2 "Homebrew bundle..."\n' >"$dir/activate"
  # The literal $PATH belongs in the generated activate line.
  # shellcheck disable=SC2016
  printf 'PATH="/opt/homebrew/bin:%s$PATH" sudo --preserve-env=PATH env brew bundle --file='"'"'%s/Brewfile'"'"' %s\n' \
    "$prefix" "$dir" "$flags" >>"$dir/activate"
}

make_closure() { # name, Brewfile marker, mas bin dir, flags, cask, declare mas
  local dir=$work/$1 cask=${5:-alpha} declare_mas=${6:-}
  [ -z "$3" ] || declare_mas=true
  mkdir -p "$dir"
  {
    printf '# case: %s\n' "$2"
    printf 'cask "%s"\n' "$cask"
    [ -z "$declare_mas" ] || printf 'mas "One", id: 1111111111\n'
  } >"$dir/Brewfile"
  write_activate "$dir" "$3" "${4:---no-upgrade --zap --force-cleanup}"
}

sets() { bash -c 'set -euo pipefail; . "$1"; cleanup_sets "$2"' _ "$lib" "$1"; }
guard() { bash -c 'set -euo pipefail; . "$1"; cleanup_guard "$2" "$3"' _ "$lib" "$1" "$2"; }
expect_guard_lists() { # closure, records, heading, name
  local out status
  out=$(sets "$1")
  [ "$out" = "$2" ] || fail "removal records are '$out', want '$2'"
  status=0
  out=$(guard "$1" false </dev/null 2>&1) || status=$?
  [ "$status" -eq 1 ] || fail "$3 without a TTY exited $status, want 1"
  case $out in
    *"$3"*"$4"*) ;;
    *) fail "the guard did not print '$3' with '$4': $out" ;;
  esac
}

# A closure without a bundle line removes nothing; the guard skips.
mkdir -p "$work/none"
printf 'echo hello\n' >"$work/none/activate"
out=$(sets "$work/none")
[ "$out" = $'mode\tnone' ] || fail "a closure with no bundle line returned '$out'"
guard "$work/none" false </dev/null >/dev/null ||
  fail "the guard did not skip a closure with no cleanup"

# Cleanup with empty sets proceeds.
make_closure empty empty ""
out=$(sets "$work/empty")
[ "$out" = $'mode\tzap' ] || fail "an empty removal set returned '$out'"
out=$(guard "$work/empty" false </dev/null) ||
  fail "the guard rejected an empty removal set"
case $out in
  *"no casks, formulae, taps or App Store apps to remove"*) ;;
  *) fail "the guard did not report an empty set: $out" ;;
esac
case $out in
  *"Proceed with Homebrew cleanup?"*) fail "the guard asked about an empty set: $out" ;;
esac

# A closure with cleanup flags but no removal flags skips the check too.
make_closure plain removals "" "--no-upgrade"
out=$(sets "$work/plain")
[ "$out" = $'mode\tnone' ] || fail "cleanup none returned '$out'"

# App Store rows come from mas list and the Brewfile, never the dry run's
# sections ([#47](https://github.com/ranokay/dotfiles/issues/47)).
make_closure removals removals "$work/mas-ok"
out=$(sets "$work/removals")
want=$'mode\tzap\ncask\talpha\ntap\tsome/tap\nmas\t3333333333\tThree Beta'
[ "$out" = "$want" ] || fail "removal records are '$out', want '$want'"

status=0
out=$(guard "$work/removals" false </dev/null 2>&1) || status=$?
[ "$status" -eq 1 ] || fail "a non-empty set without a TTY exited $status, want 1"
case $out in
  *"casks to zap:"*alpha*) ;;
  *) fail "the guard did not name the cask: $out" ;;
esac
case $out in
  *"Three Beta (3333333333)"*) ;;
  *) fail "the guard did not name the App Store app: $out" ;;
esac

status=0
out=$(guard "$work/removals" true </dev/null 2>&1) || status=$?
[ "$status" -eq 0 ] || fail "--allow-cleanup exited $status, want 0: $out"
case $out in
  *"Three Beta (3333333333)"*) ;;
  *) fail "--allow-cleanup did not list the removals: $out" ;;
esac

# Cleanup "uninstall" still names casks to remove, not to zap.
make_closure remove removals "$work/mas-ok" "--no-upgrade --force-cleanup"
status=0
out=$(guard "$work/remove" false </dev/null 2>&1) || status=$?
[ "$status" -eq 1 ] || fail "cleanup without zap exited $status, want 1"
case $out in
  *"casks to remove:"*) ;;
  *) fail "cleanup without zap was labelled zap: $out" ;;
esac
case $out in
  *"casks to zap:"*) fail "cleanup without zap said zap: $out" ;;
esac

make_closure formulae formulae ""
expect_guard_lists "$work/formulae" $'mode\tzap\nformula\tfoo' "formulae to uninstall:" foo

make_closure taps taps ""
expect_guard_lists "$work/taps" $'mode\tzap\ntap\tsome/tap' "taps to untap:" some/tap

make_closure mixed mixed "$work/mas-ok"
out=$(sets "$work/mixed")
want=$'mode\tzap\ncask\talpha\nformula\tfoo\ntap\tsome/tap\nmas\t3333333333\tThree Beta'
[ "$out" = "$want" ] || fail "mixed records are '$out', want '$want'"
status=0
out=$(guard "$work/mixed" false </dev/null 2>&1) || status=$?
[ "$status" -eq 1 ] || fail "a mixed set without a TTY exited $status, want 1"
for heading in "casks to zap:" "formulae to uninstall:" "taps to untap:" "App Store apps to uninstall:"; do
  case $out in
    *"$heading"*) ;;
    *) fail "the guard did not print '$heading': $out" ;;
  esac
done
case $out in
  *"Ignored Store App"*) fail "the guard listed the dry run's App Store section: $out" ;;
esac

make_closure unexpected unexpected ""
out=$(sets "$work/unexpected")
case $out in
  *$'mode\tunknown'*"Would uninstall npm Packages:"*) ;;
  *) fail "an unknown section returned '$out'" ;;
esac
status=0
out=$(guard "$work/unexpected" false </dev/null 2>&1) || status=$?
[ "$status" -eq 2 ] || fail "an unknown section exited $status, want 2"
case $out in
  *"Would uninstall npm Packages:"*) ;;
  *) fail "the guard did not name the unknown heading: $out" ;;
esac
status=0
out=$(guard "$work/unexpected" true </dev/null 2>&1) || status=$?
[ "$status" -eq 0 ] || fail "an unknown section with --allow-cleanup exited $status, want 0: $out"

make_closure large-unexpected large-unexpected ""
status=0
out=$(sets "$work/large-unexpected" 2>&1) || status=$?
[ "$status" -eq 0 ] || fail "a large unknown section exited $status, want 0: $out"
case $out in
  *$'mode\tunknown'*"Would uninstall npm Packages:"*) ;;
  *) fail "a large unknown section returned '$out'" ;;
esac
status=0
out=$(guard "$work/large-unexpected" true </dev/null 2>&1) || status=$?
[ "$status" -eq 0 ] || fail "a large unknown section with --allow-cleanup exited $status, want 0: $out"

make_closure large-formulae large-formulae ""
status=0
guard "$work/large-formulae" true >"$work/large-formulae.log" 2>&1 || status=$?
[ "$status" -eq 0 ] || fail "a large known set with --allow-cleanup exited $status, want 0"
grep -qx 'formulae to uninstall:' "$work/large-formulae.log" ||
  fail "a large known set did not name the formulae"
grep -qx '  pkg-9999' "$work/large-formulae.log" ||
  fail "a large known set did not list the last formula"

# A dry run that fails without a removal section is unknown (2), never empty.
make_closure broken error ""
out=$(sets "$work/broken")
case $out in
  *$'mode\tunknown'*"brew bundle cleanup failed"*) ;;
  *) fail "a failing brew returned '$out'" ;;
esac
status=0
guard "$work/broken" false </dev/null >/dev/null 2>&1 || status=$?
[ "$status" -eq 2 ] || fail "an unknown set exited $status, want 2"
status=0
guard "$work/broken" true </dev/null >/dev/null 2>&1 || status=$?
[ "$status" -eq 0 ] || fail "an unknown set with --allow-cleanup exited $status, want 0"

# A missing mas in the closure is unknown even when the Brewfile declares one.
make_closure no-mas removals "" "" alpha true
out=$(sets "$work/no-mas")
case $out in
  *$'mode\tunknown'*"no mas in the target closure"*) ;;
  *) fail "a closure without mas returned '$out'" ;;
esac

# A brew bundle line the helper cannot parse is unknown, never "no cleanup".
mkdir -p "$work/unrecognised"
printf 'brew bundle --no-upgrade\n' >"$work/unrecognised/activate"
out=$(sets "$work/unrecognised")
case $out in
  *$'mode\tunknown'*"unrecognised brew bundle line"*) ;;
  *) fail "an unrecognised activate script returned '$out'" ;;
esac
status=0
guard "$work/unrecognised" false </dev/null >/dev/null 2>&1 || status=$?
[ "$status" -eq 2 ] || fail "an unrecognised activate script exited $status, want 2"

# A failing mas list is unknown even though the dry run would list a cask:
# the App Store set cannot be read, so the cask set must not stand alone.
make_closure mas-fail removals "$work/mas-fail"
out=$(sets "$work/mas-fail")
case $out in
  *$'mode\tunknown'*"mas list failed"*) ;;
  *) fail "a failing mas list returned '$out'" ;;
esac
status=0
out=$(guard "$work/mas-fail" false </dev/null 2>&1) || status=$?
[ "$status" -eq 2 ] || fail "a failing mas list exited $status, want 2"
case $out in
  *"mas list failed"*) ;;
  *) fail "the guard did not name the mas failure: $out" ;;
esac
case $out in
  *"no casks, formulae, taps or App Store apps to remove"*) fail "a failed mas read was treated as empty: $out" ;;
esac

# Declared-cask reading still backs doctor.
cat >"$work/expected.json" <<'EOF'
{
  "casks": ["alpha", "beta"],
  "homebrew": { "cleanup": "zap", "masApps": { "One": 1111111111, "Two": 2222222222 } }
}
EOF
removed=$(bash -c 'set -euo pipefail; . "$1"; declared_casks "$2"' _ "$lib" "$work/expected.json")
[ "$removed" = $'alpha\nbeta' ] || fail "declared_casks returned '$removed'"

printf 'not json\n' >"$work/bad.json"
if bash -c 'set -euo pipefail; . "$1"; declared_casks "$2"' _ "$lib" "$work/bad.json" >/dev/null 2>&1; then
  fail "declared_casks accepted a malformed expectations file"
fi

# mas list parsing and the Brewfile declaration feed the App Store set.
cat >"$work/mas-list" <<'EOF'
 1111111111  One        (1.0)
 3333333333  Three Beta   (2.0)
EOF
bash -c '. "$1"; installed_mas_apps' _ "$lib" <"$work/mas-list" >"$work/installed-mas"
grep -qx $'3333333333\tThree Beta' "$work/installed-mas" ||
  fail "installed_mas_apps did not keep the id and name: $(cat "$work/installed-mas")"

cat >"$work/mas-Brewfile" <<'EOF'
mas "Three Beta", id: 3333333333
EOF
bash -c 'set -euo pipefail; . "$1"; brewfile_mas_apps "$2"' _ "$lib" "$work/mas-Brewfile" >"$work/declared-mas"
grep -qx $'3333333333\tThree Beta' "$work/declared-mas" ||
  fail "brewfile_mas_apps returned '$(cat "$work/declared-mas")'"
removed=$(bash -c 'set -euo pipefail; . "$1"; mas_removals "$2" "$3"' _ "$lib" "$work/declared-mas" "$work/installed-mas")
[ "$removed" = $'1111111111\tOne' ] ||
  fail "mas_removals returned '$removed', want only 1111111111\tOne"

# Rollback reads the generation below the profile's current one, never the
# current generation or the working tree's expected.json.
mkdir -p "$work/profile" "$work/dotfiles"
# rollback needs a flake to point at, not this repository's.
touch "$work/dotfiles/flake.nix"
make_closure gen-one removals "" "--no-upgrade --zap --force-cleanup" gen-one
make_closure gen-two removals "" "--no-upgrade --zap --force-cleanup" gen-two
ln -s "$work/gen-one" "$work/profile/system-1-link"
ln -s "$work/gen-two" "$work/profile/system-2-link"
ln -s system-2-link "$work/profile/system"
printf '{"casks":["expected-only"]}\n' >"$work/expected.json"
cat >"$work/rebuild" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$work/rebuild-args"
EOF
chmod +x "$work/rebuild"

status=0
out=$(MAC_SYSTEM_PROFILE="$work/profile/system" MAC_EXPECTED="$work/expected.json" \
  MAC_REBUILD="$work/rebuild" MAC_DOTFILES="$work/dotfiles" usage_allow_cleanup=true \
  bash "$task_dir/rollback" 2>&1) || status=$?
[ "$status" -eq 0 ] || fail "rollback exited $status: $out"
case $out in
  *"rollback target: generation 1 ->"*) ;;
  *) fail "rollback did not name generation 1: $out" ;;
esac
printf '%s\n' "$out" | grep -qx '  gen-one' ||
  fail "rollback did not read the target Brewfile: $out"
if printf '%s\n' "$out" | grep -qx '  gen-two'; then
  fail "rollback read the current generation's Brewfile: $out"
fi
if printf '%s\n' "$out" | grep -qx '  expected-only'; then
  fail "rollback read the working tree's expected.json: $out"
fi
[ "$(cat "$work/rebuild-args")" = "--switch-generation 1" ] ||
  fail "rollback called the rebuild stub with '$(cat "$work/rebuild-args")'"

# No generation below the current one is an error (2) before any rebuild.
mkdir -p "$work/profile-one"
make_closure only-one removals "" "--no-upgrade --zap --force-cleanup" only-one
ln -s "$work/only-one" "$work/profile-one/system-1-link"
ln -s system-1-link "$work/profile-one/system"
cat >"$work/rebuild-marker" <<EOF
#!/usr/bin/env bash
: >"$work/rebuild-called"
EOF
chmod +x "$work/rebuild-marker"
rm -f "$work/rebuild-called"
status=0
out=$(MAC_SYSTEM_PROFILE="$work/profile-one/system" MAC_EXPECTED="$work/expected.json" \
  MAC_REBUILD="$work/rebuild-marker" MAC_DOTFILES="$work/dotfiles" usage_allow_cleanup=true \
  bash "$task_dir/rollback" 2>&1) || status=$?
[ "$status" -eq 2 ] || fail "rollback without a previous generation exited $status, want 2: $out"
[ ! -e "$work/rebuild-called" ] || fail "rollback called rebuild without a previous generation"
case $out in
  *"no previous system generation"*) ;;
  *) fail "rollback did not name the missing generation: $out" ;;
esac

# A dangling previous generation is still rollback's literal target, so it is
# named and its missing closure refuses with 2 instead of inspecting an older
# generation that rollback will not run.
mkdir -p "$work/profile-dangling"
ln -s "$work/gen-one" "$work/profile-dangling/system-1-link"
ln -s "$work/store-gone" "$work/profile-dangling/system-2-link"
ln -s "$work/gen-two" "$work/profile-dangling/system-3-link"
ln -s system-3-link "$work/profile-dangling/system"
rm -f "$work/rebuild-called"
status=0
out=$(MAC_SYSTEM_PROFILE="$work/profile-dangling/system" MAC_EXPECTED="$work/expected.json" \
  MAC_REBUILD="$work/rebuild-marker" MAC_DOTFILES="$work/dotfiles" usage_allow_cleanup=false \
  bash "$task_dir/rollback" 2>&1) || status=$?
[ "$status" -eq 2 ] || fail "a dangling rollback target exited $status, want 2: $out"
[ ! -e "$work/rebuild-called" ] || fail "rollback ran rebuild against a missing closure"
case $out in
  *"rollback target: generation 2 ->"*) ;;
  *) fail "rollback did not name the dangling generation: $out" ;;
esac
case $out in
  *"no activate script"*) ;;
  *) fail "the dangling closure was not reported unknown: $out" ;;
esac

# At a terminal the guard asks through gum when it is installed, and through
# a plain prompt otherwise; only yes proceeds. MAC_FIXTURE_TTY stands in for
# the terminal and is ignored without MAC_FIXTURE=1.
cat >"$work/gum" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$work/gum-calls"
case \$1 in
  confirm) exit "\${GUM_EXIT:-0}" ;;
  choose)
    cat >"$work/gum-menu"
    [ "\${GUM_EXIT:-0}" = 0 ] || exit "\$GUM_EXIT"
    if [ -n "\${GUM_ECHO:-}" ]; then
      printf '%s\n' "\$GUM_ECHO"
    else
      awk -v n="\$GUM_PICK" '\$1 == n' "$work/gum-menu"
    fi
    ;;
esac
EOF
chmod +x "$work/gum"

for row in "0 0" "1 1" "130 1"; do
  read -r gum_exit want <<<"$row"
  rm -f "$work/gum-calls"
  status=0
  out=$(MAC_FIXTURE=1 MAC_FIXTURE_TTY=1 MAC_GUM="$work/gum" GUM_EXIT="$gum_exit" \
    guard "$work/formulae" false </dev/null 2>&1) || status=$?
  [ "$status" -eq "$want" ] || fail "gum confirm exiting $gum_exit made the guard exit $status, want $want: $out"
  [ -e "$work/gum-calls" ] || fail "the guard never called gum: $out"
  [ "$(cat "$work/gum-calls")" = "confirm --default=false Proceed with Homebrew cleanup?" ] ||
    fail "the guard called gum with '$(cat "$work/gum-calls")'"
  if [ "$want" -ne 0 ]; then
    case $out in
      *"Homebrew cleanup not confirmed"*) ;;
      *) fail "a declined gum confirm did not say so: $out" ;;
    esac
  fi
done

# A gum that fails other than by a decline or a cancel is an error, not a no.
rm -f "$work/gum-calls"
status=0
out=$(MAC_FIXTURE=1 MAC_FIXTURE_TTY=1 MAC_GUM="$work/gum" GUM_EXIT=2 \
  guard "$work/formulae" false </dev/null 2>&1) || status=$?
[ "$status" -eq 2 ] || fail "a failing gum confirm made the guard exit $status, want 2: $out"
case $out in
  *"gum confirm failed with exit 2"*) ;;
  *) fail "a failing gum confirm was not named: $out" ;;
esac

# MAC_GUM names a gum that does not exist, so the plain prompt answers.
for row in "y 0" "n 1" "x 1"; do
  read -r answer want <<<"$row"
  status=0
  out=$(printf '%s\n' "$answer" | MAC_FIXTURE=1 MAC_FIXTURE_TTY=1 MAC_GUM="$work/no-gum" \
    guard "$work/formulae" false 2>&1) || status=$?
  [ "$status" -eq "$want" ] || fail "answering '$answer' without gum exited $status, want $want: $out"
done

status=0
rm -f "$work/gum-calls"
out=$(MAC_FIXTURE_TTY=1 MAC_GUM="$work/gum" guard "$work/formulae" false </dev/null 2>&1) || status=$?
[ "$status" -eq 1 ] || fail "MAC_FIXTURE_TTY without MAC_FIXTURE exited $status, want 1: $out"
case $out in
  *"no TTY"*) ;;
  *) fail "MAC_FIXTURE_TTY alone faked a terminal: $out" ;;
esac
[ ! -e "$work/gum-calls" ] || fail "gum ran without a terminal"

# At a terminal, rollback offers every other generation through gum choose,
# previous first, and switches to the one picked by number, the previous one
# included. Without a terminal gum never runs.
mkdir -p "$work/profile-three"
make_closure gen-three removals "" "--no-upgrade --zap --force-cleanup" gen-three
ln -s "$work/gen-one" "$work/profile-three/system-1-link"
ln -s "$work/gen-two" "$work/profile-three/system-2-link"
ln -s "$work/gen-three" "$work/profile-three/system-3-link"
ln -s system-3-link "$work/profile-three/system"
roll() { # pick, gum exit, extra env
  env MAC_SYSTEM_PROFILE="$work/profile-three/system" MAC_EXPECTED="$work/expected.json" \
    MAC_REBUILD="$work/rebuild" MAC_DOTFILES="$work/dotfiles" MAC_GUM="$work/gum" \
    GUM_PICK="$1" GUM_EXIT="$2" usage_allow_cleanup=true "${@:3}" bash "$task_dir/rollback" 2>&1
}

rm -f "$work/rebuild-args" "$work/gum-calls"
out=$(roll 1 0 MAC_FIXTURE=1 MAC_FIXTURE_TTY=1) || fail "picking generation 1 exited $?: $out"
[ "$(cat "$work/gum-calls")" = "choose --header Roll back to" ] ||
  fail "rollback called gum with '$(cat "$work/gum-calls")'"
[ "$(cat "$work/gum-menu")" = "2  $work/gen-two
1  $work/gen-one" ] || fail "rollback offered '$(cat "$work/gum-menu")'"
[ "$(cat "$work/rebuild-args")" = "--switch-generation 1" ] ||
  fail "picking generation 1 called rebuild with '$(cat "$work/rebuild-args")'"
case $out in
  *"rollback target: generation 1 -> $work/gen-one"*) ;;
  *) fail "rollback did not name the picked generation: $out" ;;
esac
printf '%s\n' "$out" | grep -qx '  gen-one' || fail "rollback did not read the picked Brewfile: $out"

rm -f "$work/rebuild-args"
out=$(roll 2 0 MAC_FIXTURE=1 MAC_FIXTURE_TTY=1) || fail "picking the previous generation exited $?: $out"
[ "$(cat "$work/rebuild-args")" = "--switch-generation 2" ] ||
  fail "picking the previous generation called rebuild with '$(cat "$work/rebuild-args")'"

rm -f "$work/rebuild-args"
status=0
out=$(roll 1 130 MAC_FIXTURE=1 MAC_FIXTURE_TTY=1) || status=$?
[ "$status" -eq 1 ] || fail "a cancelled pick exited $status, want 1: $out"
[ ! -e "$work/rebuild-args" ] || fail "a cancelled pick still rebuilt"
case $out in
  *"no generation chosen"*) ;;
  *) fail "a cancelled pick did not say so: $out" ;;
esac

# A pick that is not one of the menu's numbers, such as 01 for generation 1,
# is an error before anything is rebuilt.
rm -f "$work/rebuild-args"
status=0
out=$(roll 1 0 MAC_FIXTURE=1 MAC_FIXTURE_TTY=1 GUM_ECHO="01  $work/gen-one") || status=$?
[ "$status" -eq 2 ] || fail "an unknown pick exited $status, want 2: $out"
[ ! -e "$work/rebuild-args" ] || fail "an unknown pick still rebuilt"
case $out in
  *"gum returned an unknown generation: 01  $work/gen-one"*) ;;
  *) fail "an unknown pick did not say so: $out" ;;
esac

# At a terminal without gum there is no picker: the previous generation, as
# darwin-rebuild --rollback picks it.
rm -f "$work/rebuild-args" "$work/gum-calls"
out=$(roll 1 0 MAC_FIXTURE=1 MAC_FIXTURE_TTY=1 MAC_GUM="$work/no-gum") ||
  fail "rollback at a terminal without gum exited $?: $out"
[ "$(cat "$work/rebuild-args")" = "--switch-generation 2" ] ||
  fail "rollback at a terminal without gum called rebuild with '$(cat "$work/rebuild-args")'"

rm -f "$work/rebuild-args" "$work/gum-calls"
out=$(roll 1 0) || fail "rollback without a terminal exited $?: $out"
[ ! -e "$work/gum-calls" ] || fail "gum ran without a terminal"
[ "$(cat "$work/rebuild-args")" = "--switch-generation 2" ] ||
  fail "rollback without a terminal called rebuild with '$(cat "$work/rebuild-args")'"

printf 'ok homebrew cleanup\n'

#!/usr/bin/env bash
# mac diff prints dix's closure diff whole, old closure first; a dix failure
# warns and never turns drift (1) into an error (2). The call-site check keeps
# the task passing the current closure it printed. [#37, #58]
#
# The build goes through nom when MAC_PROGRESS asks for it (a terminal does by
# default): nix's JSON log feeds nom, and the out path still reaches the task.
#
# mac diff also prints the Homebrew removals the next closure's activate
# script declares ([#47]), and the casks it upgrades: those whose version in
# the closure's pinned taps differs from the one in the Caskroom. The task is
# run end to end against a fake nix, a fake brew and a fixture Caskroom, and
# both its text lines and its --json fields are asserted. [#49]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/diff
# shellcheck disable=SC1091 # the lib path is computed at runtime
. "$here/../mise-tasks/mac/_lib"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

mkdir -p "$scratch/bin" "$scratch/dotfiles"
# The task needs a flake to point at, not this repository's.
touch "$scratch/dotfiles/flake.nix"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

cat >"$scratch/bin/dix" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$scratch/dix-args"
[ -z "\${DIX_FAIL:-}" ] || exit 2
printf 'CHANGED (1)\n[U.] clang  1.0 -> 1.1\n'
EOF

cat >"$scratch/bin/nom" <<EOF
#!/usr/bin/env bash
cat >"$scratch/nom-input"
printf 'nom drew progress\n' >&2
EOF

cat >"$scratch/bin/nix" <<EOF
#!/usr/bin/env bash
case \${1:-} in
  build)
    printf '%s\n' "\$*" >"$scratch/nix-build-args"
    printf '@nix {"action":"msg","msg":"building"}\n' >&2
    [ -z "\${BUILD_FAIL:-}" ] || exit 7
    printf '%s\n' "\$FAKE_CLOSURE"
    ;;
  *)
    printf 'fake nix: unexpected call: %s\n' "\$*" >&2
    exit 1
    ;;
esac
EOF

cat >"$scratch/bin/brew" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$scratch/brew-args"
file=
for arg in "\$@"; do
  case \$arg in --file=*) file=\${arg#--file=} ;; esac
done
case \$(sed -n 's/^# case: //p' "\$file" | head -n 1) in
  known)
    printf 'Would uninstall casks:\nalpha\nbeta\n'
    printf 'Would uninstall formulae:\nfoo\n'
    printf 'Would untap:\nsome/tap\nother/tap\n'
    exit 1
    ;;
  unknown)
    printf 'Would uninstall npm Packages:\nnpm-tool\n'
    exit 1
    ;;
  *)
    printf 'fake brew: cannot read %s\n' "\$file" >&2
    exit 1
    ;;
esac
EOF
chmod +x "$scratch/bin/dix" "$scratch/bin/nom" "$scratch/bin/nix" "$scratch/bin/brew"

status=0
out=$(DIX="$scratch/bin/dix" closure_diff next current-closure) || status=$?
[ "$status" -eq 0 ] || fail "dix diff" "exit $status, want 0"
[ "$(cat "$scratch/dix-args")" = "diff current-closure next" ] ||
  fail "dix call" "got [$(cat "$scratch/dix-args")]"
[ "$out" = "$(printf 'CHANGED (1)\n[U.] clang  1.0 -> 1.1')" ] || fail "dix output" "got [$out]"

status=0
out=$(DIX="$scratch/bin/dix" DIX_FAIL=1 closure_diff next current-closure 2>&1) || status=$?
[ "$status" -eq 0 ] || fail "dix failure" "exit $status, want 0"
[ "$out" = "warning: dix could not diff the closures" ] || fail "dix failure" "got [$out]"

# The pattern allows ${next}/${current} as well as $next/$current.
# shellcheck disable=SC2016
grep -Eq 'closure_diff[[:space:]]+"?[$][{]?next[}]?"?[[:space:]]+"?[$][{]?current[}]?"?' "$task" ||
  fail "call site" "mac diff does not pass the current closure to closure_diff"

make_closure() {
  local dir=$scratch/$1
  mkdir -p "$dir"
  printf '# case: %s\ncask "alpha"\n' "$2" >"$dir/Brewfile"
  printf "sudo env brew bundle --file='%s' --no-upgrade --zap --force-cleanup\n" \
    "$dir/Brewfile" >"$dir/activate"
}

run_diff() {
  local status=0
  MAC_NIX="$scratch/bin/nix" MAC_BREW="$scratch/bin/brew" MAC_DIX="$scratch/bin/dix" \
    MAC_NOM=${NOM_STUB:-$scratch/bin/nom} MAC_PROGRESS=${PROGRESS:-plain} MAC_DOTFILES="$scratch/dotfiles" \
    MAC_RUNNING_SYSTEM="$scratch/current-system" MAC_CASKROOM="$scratch/caskroom" \
    MAC_APPLICATIONS="$scratch/Applications" MAC_PLUTIL="$scratch/bin/plutil" \
    FAKE_CLOSURE="$1" usage_json="$2" bash "$task" >"$3" 2>"$3.err" || status=$?
  return "$status"
}

expect_text() {
  if ! cmp -s "$2" "$3"; then
    printf 'want:\n%s\ngot:\n%s\n' "$(cat "$2")" "$(cat "$3")" >&2
    fail "$1" "output differs"
  fi
}

assert_json() {
  local label=$1 file=$2 filter=$3
  shift 3
  jq -e "$@" "$filter" "$file" >/dev/null || fail "$label" "$(cat "$file")"
}

known=$scratch/closure-known
unknown=$scratch/closure-unknown
make_closure closure-known known
make_closure closure-unknown unknown
# The running system is a fixture link, not the machine's /run/current-system.
mkdir -p "$scratch/closure-running"
ln -s "$scratch/closure-running" "$scratch/current-system"

# The known set is the task's own text and JSON contract. [#49]
cat >"$scratch/known.expected" <<EOF
drift: $known
casks to zap: alpha beta
casks to upgrade: none
formulae to uninstall: foo
taps to untap: some/tap other/tap
App Store apps to uninstall: none
CHANGED (1)
[U.] clang  1.0 -> 1.1
EOF
status=0
run_diff "$known" false "$scratch/known.out" || status=$?
[ "$status" -eq 1 ] ||
  fail "known text" "exit $status, want 1: $(cat "$scratch/known.out" "$scratch/known.out.err")"
expect_text "known text" "$scratch/known.expected" "$scratch/known.out"
[ "$(cat "$scratch/nix-build-args")" = "build --no-link --print-out-paths $scratch/dotfiles#darwinConfigurations.mac.system" ] ||
  fail "build args" "got [$(cat "$scratch/nix-build-args")]"
[ "$(cat "$scratch/brew-args")" = "bundle cleanup --file=$known/Brewfile" ] ||
  fail "brew args" "got [$(cat "$scratch/brew-args")]"
[ "$(cat "$scratch/dix-args")" = "diff $scratch/closure-running $known" ] ||
  fail "dix args" "got [$(cat "$scratch/dix-args")]"

# Through nom: the same text on stdout, nix's JSON log in nom, nom's drawing
# on stderr.
status=0
PROGRESS=nom run_diff "$known" false "$scratch/nom.out" || status=$?
[ "$status" -eq 1 ] || fail "nom text" "exit $status, want 1: $(cat "$scratch/nom.out" "$scratch/nom.out.err")"
expect_text "nom text" "$scratch/known.expected" "$scratch/nom.out"
[ "$(cat "$scratch/nix-build-args")" = "build --no-link --print-out-paths --log-format internal-json -v $scratch/dotfiles#darwinConfigurations.mac.system" ] ||
  fail "nom build args" "got [$(cat "$scratch/nix-build-args")]"
grep -qF '@nix {"action":"msg","msg":"building"}' "$scratch/nom-input" ||
  fail "nom input" "got [$(cat "$scratch/nom-input")]"
grep -qx 'nom drew progress' "$scratch/nom.out.err" || fail "nom output" "got [$(cat "$scratch/nom.out.err")]"

# nom exits 0 after drawing a failed build; pipefail still reports nix's exit.
status=0
BUILD_FAIL=1 PROGRESS=nom run_diff "$known" false "$scratch/nom-fail.out" || status=$?
[ "$status" -eq 2 ] || fail "nom failed build" "exit $status, want 2: $(cat "$scratch/nom-fail.out.err")"
grep -qF "nix build failed with exit 7" "$scratch/nom-fail.out.err" ||
  fail "nom failed build" "got [$(cat "$scratch/nom-fail.out.err")]"

# A forced nom that is not installed is an error naming it, before any build.
status=0
: >"$scratch/nix-build-args"
NOM_STUB=$scratch/bin/no-nom PROGRESS=nom run_diff "$known" false "$scratch/no-nom.out" || status=$?
[ "$status" -eq 2 ] || fail "missing nom" "exit $status, want 2: $(cat "$scratch/no-nom.out.err")"
grep -qF "MAC_PROGRESS=nom, but $scratch/bin/no-nom is not on PATH" "$scratch/no-nom.out.err" ||
  fail "missing nom" "got [$(cat "$scratch/no-nom.out.err")]"
[ ! -s "$scratch/nix-build-args" ] || fail "missing nom" "built anyway"

# auto guesses from the terminal; the test has none on stderr, so plain.
status=0
PROGRESS=auto run_diff "$known" false "$scratch/auto.out" || status=$?
[ "$status" -eq 1 ] || fail "auto progress" "exit $status, want 1: $(cat "$scratch/auto.out.err")"
expect_text "auto progress" "$scratch/known.expected" "$scratch/auto.out"
[ "$(cat "$scratch/nix-build-args")" = "build --no-link --print-out-paths $scratch/dotfiles#darwinConfigurations.mac.system" ] ||
  fail "auto progress" "built through nom: [$(cat "$scratch/nix-build-args")]"
if grep -qx 'nom drew progress' "$scratch/auto.out.err"; then
  fail "auto progress" "nom drew without a terminal"
fi

# Any other MAC_PROGRESS warns and guesses; without a terminal that is plain.
status=0
PROGRESS=bogus run_diff "$known" false "$scratch/bogus.out" || status=$?
[ "$status" -eq 1 ] || fail "unknown progress" "exit $status, want 1: $(cat "$scratch/bogus.out.err")"
expect_text "unknown progress" "$scratch/known.expected" "$scratch/bogus.out"
grep -qF "MAC_PROGRESS=bogus is not nom, plain or auto" "$scratch/bogus.out.err" ||
  fail "unknown progress" "no warning: [$(cat "$scratch/bogus.out.err")]"

status=0
run_diff "$known" true "$scratch/known.json" || status=$?
[ "$status" -eq 1 ] || fail "known json" "exit $status, want 1: $(cat "$scratch/known.json")"
# shellcheck disable=SC2016 # $next is jq's variable, not a shell one
assert_json "known json next" "$scratch/known.json" '.next == $next' --arg next "$known"
assert_json "known json drift" "$scratch/known.json" '.drift == true'
assert_json "known json cleanup" "$scratch/known.json" '.cleanup == "zap"'
assert_json "known json casks" "$scratch/known.json" '.casks_to_remove == ["alpha", "beta"]'
assert_json "known json formulae" "$scratch/known.json" '.formulae_to_uninstall == ["foo"]'
assert_json "known json taps" "$scratch/known.json" '.taps_to_untap == ["some/tap", "other/tap"]'
assert_json "known json apps" "$scratch/known.json" '.app_store_apps_to_uninstall == []'
assert_json "known json upgrades" "$scratch/known.json" '.casks_to_upgrade == []'

# An unknown section must leave every set null, never an empty array. [#49]
unreadable='unknown (unrecognised brew cleanup section "Would uninstall npm Packages:")'
cat >"$scratch/unknown.expected" <<EOF
drift: $unknown
casks to remove: $unreadable
casks to upgrade: none
formulae to uninstall: $unreadable
taps to untap: $unreadable
App Store apps to uninstall: $unreadable
CHANGED (1)
[U.] clang  1.0 -> 1.1
EOF
status=0
run_diff "$unknown" false "$scratch/unknown.out" || status=$?
[ "$status" -eq 2 ] ||
  fail "unknown text" "exit $status, want 2: $(cat "$scratch/unknown.out" "$scratch/unknown.out.err")"
expect_text "unknown text" "$scratch/unknown.expected" "$scratch/unknown.out"

status=0
run_diff "$unknown" true "$scratch/unknown.json" || status=$?
[ "$status" -eq 2 ] || fail "unknown json" "exit $status, want 2: $(cat "$scratch/unknown.json")"
assert_json "unknown json drift" "$scratch/unknown.json" '.drift == true'
assert_json "unknown json cleanup" "$scratch/unknown.json" '.cleanup == "unknown"'
assert_json "unknown json casks" "$scratch/unknown.json" 'has("casks_to_remove") and .casks_to_remove == null'
assert_json "unknown json formulae" "$scratch/unknown.json" 'has("formulae_to_uninstall") and .formulae_to_uninstall == null'
assert_json "unknown json taps" "$scratch/unknown.json" 'has("taps_to_untap") and .taps_to_untap == null'
assert_json "unknown json apps" "$scratch/unknown.json" 'has("app_store_apps_to_uninstall") and .app_store_apps_to_uninstall == null'

# With upgrades on, the pinned taps name the version each installed cask
# moves to: the newest Caskroom version is the installed one. A cask with no
# fixed version, one not installed yet and one already at the pin are not
# upgrades. A cask that updates itself is one only when its app reports a
# version older than the pin, in brew's order (02 is newer than stable_02).
# Versions with a different number of dots do not compare (studio), so the
# build version decides where it can (build), and a short version the install
# record still names is older (grown). An app that cannot be read is skipped.
up=$scratch/closure-upgrade
taps=$scratch/taps
casks=$taps/homebrew/homebrew-cask/Casks
mkdir -p "$up" "$casks/a" "$casks/b" "$casks/g" "$casks/l" "$casks/m" "$casks/n" "$casks/s" "$taps/other/homebrew-tap/Casks"
cask_file() { # path version-line [extra-lines]
  printf 'cask "x" do\n  %s\n%s\nend\n' "$2" "${3:-}" >"$1"
}
self_updating() { # app
  printf '  auto_updates true\n  app "%s"' "$1"
}
cask_file "$casks/a/alpha.rb" 'version "1.1"'
cask_file "$casks/s/self.rb" 'version "3.0"' "$(self_updating Self.app)"
cask_file "$casks/b/behind.rb" 'version "3.0,300"' "$(self_updating Behind.app)"
cask_file "$casks/m/mixed.rb" 'version "1.0.stable_02"' "$(self_updating Mixed.app)"
cask_file "$casks/n/noapp.rb" 'version "9.0"' "$(self_updating Missing.app)"
cask_file "$casks/s/studio.rb" 'version "2026.2.3.6,rabbit3"' "$(self_updating Studio.app)"
cask_file "$casks/b/build.rb" 'version "5.0.1,300"' "$(self_updating Build.app)"
cask_file "$casks/b/built.rb" 'version "5.0.1,300"' "$(self_updating Built.app)"
cask_file "$casks/g/grown.rb" 'version "2.0.1"' "$(self_updating Grown.app)"
cask_file "$casks/l/latest.rb" 'version :latest'
cask_file "$casks/n/new.rb" 'version "1.0"'
cask_file "$casks/s/same.rb" 'version "2.0"'
cask_file "$taps/other/homebrew-tap/Casks/tapped.rb" 'version "5.1,abc"'
for dir in alpha/0.9 alpha/1.0 alpha/.metadata self/2.0 behind/2.0,200 mixed/0.9 noapp/8.0 \
  studio/2026.2.2.11,rabbit2 build/5.0.0,200 built/5.0.0,200 grown/2.0 latest/latest same/2.0 tapped/5.0,abc; do
  mkdir -p "$scratch/caskroom/$dir"
done
# The fixture plutil reads KEY=value lines in place of a binary Info.plist,
# and refuses any call but `-extract KEY raw FILE`, logging the rest: every
# run below starts with an empty log and fails on a logged call, so a changed
# call shape cannot silently skip every self-updating cask.
cat >"$scratch/bin/plutil" <<EOF
#!/usr/bin/env bash
if [ "\$#" -ne 4 ] || [ "\$1" != -extract ] || [ "\$3" != raw ]; then
  printf '%s\\n' "\$*" >>"$scratch/plutil-misuse"
  exit 9
fi
value=\$(sed -n "s/^\$2=//p" "\$4")
[ -n "\$value" ] || exit 1
printf '%s\\n' "\$value"
EOF
chmod +x "$scratch/bin/plutil"
info_plist() { # app short build
  mkdir -p "$scratch/Applications/$1/Contents"
  printf 'CFBundleShortVersionString=%s\nCFBundleVersion=%s\n' "$2" "$3" \
    >"$scratch/Applications/$1/Contents/Info.plist"
}
info_plist Self.app 3.0 3000
info_plist Behind.app 2.5 250
info_plist Mixed.app 1.0.02 1002
info_plist Studio.app 2025.3 AI-253.31033.145.2533.15113396
info_plist Build.app 5.0 200
info_plist Built.app 5.0 300
info_plist Grown.app 2.0 20
printf '# case: known\n' >"$up/Brewfile"
for cask in alpha self behind mixed noapp studio build built grown latest new same other/tap/tapped; do
  printf 'cask "%s"\n' "$cask" >>"$up/Brewfile"
done
printf 'ln -shf "%s" "/opt/homebrew/Library/Taps"\n' "$taps" >"$scratch/fixture-setup-homebrew"
{
  printf '%s\n' "$scratch/fixture-setup-homebrew"
  printf "sudo env brew bundle --file='%s' --zap --force-cleanup\n" "$up/Brewfile"
} >"$up/activate"
cat >"$scratch/upgrade.expected" <<EOF
drift: $up
casks to zap: alpha beta
casks to upgrade: alpha (1.0 -> 1.1) behind (2.0,200 -> 3.0,300) build (5.0.0,200 -> 5.0.1,300) grown (2.0 -> 2.0.1) other/tap/tapped (5.0,abc -> 5.1,abc)
formulae to uninstall: foo
taps to untap: some/tap other/tap
App Store apps to uninstall: none
CHANGED (1)
[U.] clang  1.0 -> 1.1
EOF
# Every run from here on starts with no misuse log and is checked after;
# plutil_clean also removes the log, so no run can inherit one.
plutil_clean() { # label
  [ ! -e "$scratch/plutil-misuse" ] || fail "$1" "plutil called as: $(cat "$scratch/plutil-misuse")"
  rm -f "$scratch/plutil-misuse"
}
status=0
rm -f "$scratch/plutil-misuse"
run_diff "$up" false "$scratch/upgrade.out" || status=$?
[ "$status" -eq 1 ] || fail "upgrade text" "exit $status, want 1: $(cat "$scratch/upgrade.out.err")"
expect_text "upgrade text" "$scratch/upgrade.expected" "$scratch/upgrade.out"
plutil_clean "upgrade text"
status=0
rm -f "$scratch/plutil-misuse"
run_diff "$up" true "$scratch/upgrade.json" || status=$?
[ "$status" -eq 1 ] || fail "upgrade json" "exit $status, want 1: $(cat "$scratch/upgrade.json")"
plutil_clean "upgrade json"
assert_json "upgrade json" "$scratch/upgrade.json" \
  '.casks_to_upgrade == [{cask: "alpha", installed: "1.0", pinned: "1.1"}, {cask: "behind", installed: "2.0,200", pinned: "3.0,300"}, {cask: "build", installed: "5.0.0,200", pinned: "5.0.1,300"}, {cask: "grown", installed: "2.0", pinned: "2.0.1"}, {cask: "other/tap/tapped", installed: "5.0,abc", pinned: "5.1,abc"}]'

# Without readable pinned taps the upgrades are unknown, but that is no
# error: the exit stays the drift's.
rm "$scratch/fixture-setup-homebrew"
status=0
rm -f "$scratch/plutil-misuse"
run_diff "$up" false "$scratch/no-taps.out" || status=$?
plutil_clean "no taps"
[ "$status" -eq 1 ] || fail "no taps" "exit $status, want 1: $(cat "$scratch/no-taps.out.err")"
grep -qx 'casks to upgrade: unknown (the closure names no readable Brewfile or pinned taps)' "$scratch/no-taps.out" ||
  fail "no taps" "$(cat "$scratch/no-taps.out")"
status=0
run_diff "$up" true "$scratch/no-taps.json" || status=$?
plutil_clean "no taps json"
[ "$status" -eq 1 ] || fail "no taps json" "exit $status, want 1: $(cat "$scratch/no-taps.json")"
assert_json "no taps json" "$scratch/no-taps.json" 'has("casks_to_upgrade") and .casks_to_upgrade == null'

printf 'ok mac diff\n'

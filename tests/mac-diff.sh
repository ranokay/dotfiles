#!/usr/bin/env bash
# mac diff prints only the first 80 lines of the closure diff, and the reader
# must consume all input: head closes the pipe, and under pipefail the writer's
# SIGPIPE made a long diff exit 141 instead of drift (1). The fake nix emits
# more than the 64 KiB pipe buffer, so a reader that exits early really kills
# the writer. The pipeline is the one mac diff calls; the call-site check keeps
# the task calling it. [#37]
#
# mac diff also prints the Homebrew removals the next closure's activate
# script declares ([#47]). The task is run end to end against a fake nix and a
# fake brew, and both its text lines and its --json fields are asserted. [#49]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/diff
# shellcheck disable=SC1091
. "$here/../mise-tasks/mac/_lib"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

mkdir -p "$scratch/bin"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

# The truncation fixture emits more than the 64 KiB pipe buffer.
cat >"$scratch/bin/nix-long" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$scratch/nix-args"
seq 200000
EOF

# The mac diff fixture: `build` answers with the closure named by FAKE_CLOSURE
# and `store diff-closures` prints a short diff, so the whole output stays
# assertable.
cat >"$scratch/bin/nix" <<EOF
#!/usr/bin/env bash
case \${1:-} in
  build)
    printf '%s\n' "\$*" >"$scratch/nix-build-args"
    printf '%s\n' "\$FAKE_CLOSURE"
    ;;
  store)
    printf 'clang: 1.0 -> 1.1\nfoo: 2 -> 3\n'
    ;;
  *)
    printf 'fake nix: unexpected call: %s\n' "\$*" >&2
    exit 1
    ;;
esac
EOF

# The canned `brew bundle cleanup` dry run; the Brewfile picks the case.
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
chmod +x "$scratch/bin/nix-long" "$scratch/bin/nix" "$scratch/bin/brew"

status=0
out=$(NIX="$scratch/bin/nix-long" closure_diff next current-closure) || status=$?
[ "$status" -eq 0 ] || fail "long diff" "exit $status, want 0 (SIGPIPE)"

[ "$(cat "$scratch/nix-args")" = "store diff-closures current-closure next" ] ||
  fail "nix call" "got [$(cat "$scratch/nix-args")]"

got=$(printf '%s\n' "$out" | awk 'END { print NR }')
[ "$got" -eq 80 ] || fail "line count" "$got lines, want 80"

first=$(printf '%s\n' "$out" | sed -n '1p')
last=$(printf '%s\n' "$out" | sed -n '$p')
if [ "$first" -ne 1 ] || [ "$last" -ne 80 ]; then
  fail "contents" "first $first last $last, want 1..80"
fi

# The pattern allows ${next}/${current} as well as $next/$current.
# shellcheck disable=SC2016
grep -Eq 'closure_diff[[:space:]]+"?[$][{]?next[}]?"?[[:space:]]+"?[$][{]?current[}]?"?' "$task" ||
  fail "call site" "mac diff does not pass the current closure to closure_diff"

# A system closure is a directory whose activate script names a Brewfile; the
# task reads the cleanup mode and removal set from that script.
make_closure() { # name, Brewfile case marker
  local dir=$scratch/$1
  mkdir -p "$dir"
  printf '# case: %s\ncask "alpha"\n' "$2" >"$dir/Brewfile"
  printf "sudo env brew bundle --file='%s' --no-upgrade --zap --force-cleanup\n" \
    "$dir/Brewfile" >"$dir/activate"
}

run_diff() { # closure, json (true|false), stdout file
  local status=0
  MAC_NIX="$scratch/bin/nix" MAC_BREW="$scratch/bin/brew" MAC_DOTFILES="$here/.." \
    FAKE_CLOSURE="$1" usage_json="$2" bash "$task" >"$3" 2>"$3.err" || status=$?
  printf '%s' "$status"
}

expect_text() { # label, expected file, actual file
  if ! cmp -s "$2" "$3"; then
    printf 'want:\n%s\ngot:\n%s\n' "$(cat "$2")" "$(cat "$3")" >&2
    fail "$1" "output differs"
  fi
}

assert_json() { # label, file, filter, jq options
  local label=$1 file=$2 filter=$3
  shift 3
  jq -e "$@" "$filter" "$file" >/dev/null || fail "$label" "$(cat "$file")"
}

known=$scratch/closure-known
unknown=$scratch/closure-unknown
make_closure closure-known known
make_closure closure-unknown unknown

# A known removal set: every text line and every JSON field is the task's.
cat >"$scratch/known.expected" <<EOF
drift: $known
casks to zap: alpha beta
formulae to uninstall: foo
taps to untap: some/tap other/tap
App Store apps to uninstall: none
clang: 1.0 -> 1.1
foo: 2 -> 3
EOF
status=$(run_diff "$known" false "$scratch/known.out")
[ "$status" -eq 1 ] ||
  fail "known text" "exit $status, want 1: $(cat "$scratch/known.out" "$scratch/known.out.err")"
expect_text "known text" "$scratch/known.expected" "$scratch/known.out"
[ "$(cat "$scratch/nix-build-args")" = "build --no-link --print-out-paths $here/..#darwinConfigurations.mac.system" ] ||
  fail "build args" "got [$(cat "$scratch/nix-build-args")]"
[ "$(cat "$scratch/brew-args")" = "bundle cleanup --file=$known/Brewfile" ] ||
  fail "brew args" "got [$(cat "$scratch/brew-args")]"

status=$(run_diff "$known" true "$scratch/known.json")
[ "$status" -eq 1 ] || fail "known json" "exit $status, want 1: $(cat "$scratch/known.json")"
# shellcheck disable=SC2016 # $next is jq's variable, not a shell one
assert_json "known json next" "$scratch/known.json" '.next == $next' --arg next "$known"
assert_json "known json drift" "$scratch/known.json" '.drift == true'
assert_json "known json cleanup" "$scratch/known.json" '.cleanup == "zap"'
assert_json "known json casks" "$scratch/known.json" '.casks_to_remove == ["alpha", "beta"]'
assert_json "known json formulae" "$scratch/known.json" '.formulae_to_uninstall == ["foo"]'
assert_json "known json taps" "$scratch/known.json" '.taps_to_untap == ["some/tap", "other/tap"]'
assert_json "known json apps" "$scratch/known.json" '.app_store_apps_to_uninstall == []'

# An unknown section leaves every removal set unknown: null in JSON, never an
# empty array, and the text names the unreadable section.
unreadable='unknown (unrecognised brew cleanup section "Would uninstall npm Packages:")'
cat >"$scratch/unknown.expected" <<EOF
drift: $unknown
casks to remove: $unreadable
formulae to uninstall: $unreadable
taps to untap: $unreadable
App Store apps to uninstall: $unreadable
clang: 1.0 -> 1.1
foo: 2 -> 3
EOF
status=$(run_diff "$unknown" false "$scratch/unknown.out")
[ "$status" -eq 2 ] ||
  fail "unknown text" "exit $status, want 2: $(cat "$scratch/unknown.out" "$scratch/unknown.out.err")"
expect_text "unknown text" "$scratch/unknown.expected" "$scratch/unknown.out"

status=$(run_diff "$unknown" true "$scratch/unknown.json")
[ "$status" -eq 2 ] || fail "unknown json" "exit $status, want 2: $(cat "$scratch/unknown.json")"
assert_json "unknown json drift" "$scratch/unknown.json" '.drift == true'
assert_json "unknown json cleanup" "$scratch/unknown.json" '.cleanup == "unknown"'
assert_json "unknown json casks" "$scratch/unknown.json" '.casks_to_remove == null'
assert_json "unknown json formulae" "$scratch/unknown.json" '.formulae_to_uninstall == null'
assert_json "unknown json taps" "$scratch/unknown.json" '.taps_to_untap == null'
assert_json "unknown json apps" "$scratch/unknown.json" '.app_store_apps_to_uninstall == null'

printf 'ok mac diff\n'

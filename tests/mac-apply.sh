#!/usr/bin/env bash
# `mac apply` must activate the closure whose Homebrew removals it listed. A
# second evaluation between the guard and activation (darwin-rebuild switch
# --flake) could activate a different system. The stub nix returns a new
# closure on every build, so a second build would be caught.
#
# Without the MAC_ACTIVATE seam, activation is what the pinned
# `darwin-rebuild switch` does: `nix-env -p <profile> --set <closure>` (the
# new generation link), then `<closure>/activate` (which links
# /run/current-system), both as root. Stub sudo and nix-env record the order.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

mkdir -p "$work/dotfiles" "$work/bin"
touch "$work/dotfiles/flake.nix"
for n in 1 2; do
  mkdir -p "$work/closure-$n"
  # No bundle line: the guard finds nothing to remove and does not ask.
  cat >"$work/closure-$n/activate" <<'EOF'
#!/usr/bin/env bash
printf 'activate %s\n' "$0" >>"$STUB_DIR/log"
EOF
  chmod +x "$work/closure-$n/activate"
done

cat >"$work/bin/nix" <<'EOF'
#!/usr/bin/env bash
# Each build returns the next closure, as if the tree changed in between.
n=$(($(cat "$STUB_DIR/builds" 2>/dev/null || echo 0) + 1))
printf '%s' "$n" >"$STUB_DIR/builds"
printf '%s/closure-%s\n' "$STUB_DIR" "$n"
EOF
# The seam's activation also changes a value macOS reads only at login, so
# apply asks for a logout; the closures' activate scripts change nothing.
cat >"$work/bin/activate" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$1" >>"$STUB_DIR/activated"
printf 'activated\n' >>"$STUB_DIR/log"
printf 'NSGlobalDomain\tKeyRepeat\t2\n' >"$STUB_DIR/defaults"
EOF
cat >"$work/bin/defaults" <<'EOF'
#!/usr/bin/env bash
[ "$1" = read ] || exit 1
awk -F '\t' -v d="$2" -v k="$3" '$1 == d && $2 == k { print $3; found = 1 } END { exit !found }' "$STUB_DIR/defaults"
EOF
printf '%s\n' '{"defaults":[{"domain":"NSGlobalDomain","key":"KeyRepeat","value":"2","byHost":false,"atLogin":true}]}' \
  >"$work/expected.json"
cat >"$work/bin/dix" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$STUB_DIR/dix-args"
EOF
cat >"$work/bin/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"$STUB_DIR/log"
exec "$@"
EOF
cat >"$work/bin/nix-env" <<'EOF'
#!/usr/bin/env bash
printf 'nix-env %s\n' "$*" >>"$STUB_DIR/log"
EOF
cat >"$work/bin/doctor" <<'EOF'
#!/usr/bin/env bash
printf 'doctor\n' >>"$STUB_DIR/log"
EOF
chmod +x "$work/bin/nix" "$work/bin/activate" "$work/bin/sudo" "$work/bin/nix-env" "$work/bin/dix" "$work/bin/doctor" \
  "$work/bin/defaults"

# The running system is a fixture link, so the diff's old side never depends
# on the machine the test runs on.
mkdir -p "$work/closure-0"
ln -s "$work/closure-0" "$work/current-system"

apply() { # env...
  local status=0
  rm -rf "$work/builds" "$work/activated" "$work/log" "$work/dix-args" "$work/state"
  printf 'NSGlobalDomain\tKeyRepeat\t6\n' >"$work/defaults"
  env STUB_DIR="$work" MAC_DOTFILES="$work/dotfiles" MAC_NIX="$work/bin/nix" \
    MAC_EXPECTED="$work/expected.json" XDG_STATE_HOME="$work/state" \
    MAC_DOCTOR="$work/bin/doctor" MAC_HOMEBREW_TAPS="$work/taps" \
    MAC_DIX="$work/bin/dix" MAC_PROGRESS=plain MAC_RUNNING_SYSTEM="$work/current-system" \
    MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" "$@" \
    bash "$here/../mise-tasks/mac/apply" >"$work/out" 2>&1 || status=$?
  [ "$status" -eq 0 ] || fail "apply" "exit $status: $(cat "$work/out")"
}

started=$(date +%s)
apply MAC_ACTIVATE="$work/bin/activate"
[ "$(cat "$work/builds")" = 1 ] || fail "apply" "built $(cat "$work/builds") times, want 1"
[ "$(cat "$work/activated")" = "$work/closure-1" ] ||
  fail "apply" "activated [$(cat "$work/activated")], want the guarded $work/closure-1"
[ "$(cat "$work/log")" = "$(printf 'activated\ndoctor')" ] ||
  fail "apply" "order [$(cat "$work/log")], want activation then doctor"
# The package diff shown before the removals is the running system's against
# the guarded closure's.
[ "$(cat "$work/dix-args")" = "diff $work/closure-0 $work/closure-1" ] ||
  fail "apply" "dix diffed [$(cat "$work/dix-args")], want the running system against the guarded closure"
printf 'ok apply activates the guarded closure\n'
grep -qF "log out and back in to finish: NSGlobalDomain KeyRepeat" "$work/out" ||
  fail "at-login" "no logout line: $(cat "$work/out")"
[ "$(tail -n +2 "$work/state/mac/logout-pending")" = "NSGlobalDomain KeyRepeat" ] ||
  fail "at-login" "recorded [$(cat "$work/state/mac/logout-pending" 2>/dev/null)]"
# Doctor keys on the stamp, so it must be this apply's time.
applied=$(awk -F '\t' 'NR == 1 && $1 == "applied" { print $2 }' "$work/state/mac/logout-pending")
[ "${applied:-0}" -ge "$started" ] || fail "at-login" "stamped [$applied], want at least $started"
printf 'ok apply says when an activation changed a setting read at login\n'

# A first activation has no running system: apply says so instead of asking
# dix to diff a missing path, and still activates.
apply MAC_ACTIVATE="$work/bin/activate" MAC_RUNNING_SYSTEM="$work/no-system"
[ ! -e "$work/dix-args" ] || fail "first activation" "dix ran: [$(cat "$work/dix-args")]"
grep -qF "no running system at $work/no-system" "$work/out" ||
  fail "first activation" "did not say so: $(cat "$work/out")"
[ "$(cat "$work/activated")" = "$work/closure-1" ] || fail "first activation" "did not activate"
printf 'ok a first activation skips the diff and activates\n'

profile=$work/profiles/system
apply MAC_NIX_ENV="$work/bin/nix-env" MAC_SYSTEM_PROFILE="$profile"
want=$(printf '%s\n' \
  "sudo $work/bin/nix-env -p $profile --set $work/closure-1" \
  "nix-env -p $profile --set $work/closure-1" \
  "sudo $work/closure-1/activate" \
  "activate $work/closure-1/activate" \
  doctor)
[ "$(cat "$work/log")" = "$want" ] || fail "switch steps" "got:
$(cat "$work/log")
want:
$want"
printf 'ok apply sets the profile, then activates, as darwin-rebuild switch does\n'
! grep -q 'log out' "$work/out" || fail "at-login" "asked for a logout with nothing changed: $(cat "$work/out")"
[ ! -e "$work/state/mac/logout-pending" ] || fail "at-login" "recorded with nothing changed"
printf 'ok apply asks for no logout when nothing read at login changed\n'

# A closure without an activate script is refused before sudo runs anything.
mkdir -p "$work/no-activate"
: >"$work/log"
status=0
out=$(STUB_DIR="$work" MAC_NIX_ENV="$work/bin/nix-env" MAC_SYSTEM_PROFILE="$profile" \
  MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" bash -c '. "$1"; activate_system "$2"' \
  _ "$here/../mise-tasks/mac/_lib" "$work/no-activate" 2>&1) || status=$?
[ "$status" -eq 2 ] || fail "no activate script" "exit $status, want 2: $out"
case $out in
  *"no activate script in $work/no-activate"*) ;;
  *) fail "no activate script" "did not name the closure: $out" ;;
esac
[ ! -s "$work/log" ] || fail "no activate script" "ran [$(cat "$work/log")] before refusing"
printf 'ok a closure without activate is refused before sudo\n'

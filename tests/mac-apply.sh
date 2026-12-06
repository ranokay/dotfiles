#!/usr/bin/env bash
# `mac apply` must activate the closure whose Homebrew removals it listed. A
# second evaluation between the guard and activation (darwin-rebuild switch
# --flake) could activate a different system. The stub nix returns a new
# closure on every build, so a second build would be caught.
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
  printf 'echo activated\n' >"$work/closure-$n/activate"
  chmod +x "$work/closure-$n/activate"
done

cat >"$work/bin/nix" <<'EOF'
#!/usr/bin/env bash
# Each build returns the next closure, as if the tree changed in between.
n=$(($(cat "$STUB_DIR/builds" 2>/dev/null || echo 0) + 1))
printf '%s' "$n" >"$STUB_DIR/builds"
printf '%s/closure-%s\n' "$STUB_DIR" "$n"
EOF
cat >"$work/bin/activate" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$1" >>"$STUB_DIR/activated"
EOF
printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/doctor"
chmod +x "$work/bin/nix" "$work/bin/activate" "$work/bin/doctor"

STUB_DIR=$work MAC_DOTFILES="$work/dotfiles" MAC_NIX="$work/bin/nix" \
  MAC_ACTIVATE="$work/bin/activate" MAC_DOCTOR="$work/bin/doctor" \
  MAC_HOMEBREW_TAPS="$work/taps" \
  bash "$here/../mise-tasks/mac/apply" >"$work/out" 2>&1 ||
  fail "apply" "exit $?: $(cat "$work/out")"

[ "$(cat "$work/builds")" = 1 ] || fail "apply" "built $(cat "$work/builds") times, want 1"
[ "$(cat "$work/activated")" = "$work/closure-1" ] ||
  fail "apply" "activated [$(cat "$work/activated")], want the guarded $work/closure-1"
printf 'ok apply activates the guarded closure\n'

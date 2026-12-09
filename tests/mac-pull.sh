#!/usr/bin/env bash
# `mac apply --pull` fast-forwards the checkout to origin's main before it
# builds, and only when that cannot lose or mix work: it refuses another
# branch, a detached HEAD, uncommitted changes and local commits origin
# lacks, each an error (2) before anything is built. A checkout level with
# origin goes on to apply. The origin is a local bare repository.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/apply
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

export GIT_CONFIG_GLOBAL=$work/gitconfig GIT_CONFIG_NOSYSTEM=1
git config --global user.name test
git config --global user.email test@example.com
git config --global commit.gpgsign false
git config --global init.defaultBranch main

git init -q --bare "$work/origin.git"
git clone -q "$work/origin.git" "$work/upstream" 2>/dev/null
touch "$work/upstream/flake.nix"
git -C "$work/upstream" add flake.nix
git -C "$work/upstream" commit -q -m base
git -C "$work/upstream" push -q origin main
git clone -q "$work/origin.git" "$work/dotfiles"

# The build stops the task right after the pull step: whether it was reached
# is the "pull let apply go on" signal, and nothing is activated.
mkdir -p "$work/bin"
cat >"$work/bin/nix" <<'STUB'
#!/usr/bin/env bash
printf 'build\n' >>"$STUB_DIR/log"
exit 3
STUB
chmod +x "$work/bin/nix"

run() { # want-exit name
  local status=0
  : >"$work/log"
  STUB_DIR=$work MAC_FIXTURE=1 MAC_DOTFILES="$work/dotfiles" MAC_NIX="$work/bin/nix" \
    MAC_HOMEBREW_TAPS="$work/no-taps" GIT_CEILING_DIRECTORIES="$work" usage_pull=true \
    bash "$task" >"$work/out" 2>&1 || status=$?
  [ "$status" -eq "$1" ] || fail "$2" "exit $status, want $1: $(cat "$work/out")"
}

upstream_commit() {
  git -C "$work/upstream" commit -q --allow-empty -m "$1"
  git -C "$work/upstream" push -q origin main
}

# Behind: fast-forwarded, then the build runs (and the stub fails it).
upstream_commit one
upstream_commit two
run 2 behind
[ "$(git -C "$work/dotfiles" rev-parse HEAD)" = "$(git -C "$work/upstream" rev-parse HEAD)" ] ||
  fail behind "the checkout did not reach origin's main"
grep -q 'pulled 2 commit(s)' "$work/out" || fail behind "$(cat "$work/out")"
grep -q build "$work/log" || fail behind "apply did not go on to build"
printf 'ok behind\n'

# Level: nothing to pull, apply goes on.
run 2 level
grep -q 'level with origin' "$work/out" || fail level "$(cat "$work/out")"
grep -q build "$work/log" || fail level "apply did not go on to build"
printf 'ok level\n'

refuses() { # name pattern
  local before
  before=$(git -C "$work/dotfiles" rev-parse HEAD)
  run 2 "$1"
  grep -q "$2" "$work/out" || fail "$1" "$(cat "$work/out")"
  [ ! -s "$work/log" ] || fail "$1" "built after refusing"
  [ "$(git -C "$work/dotfiles" rev-parse HEAD)" = "$before" ] || fail "$1" "moved HEAD"
  printf 'ok %s\n' "$1"
}

upstream_commit three
printf 'local\n' >>"$work/dotfiles/flake.nix"
refuses dirty 'uncommitted changes'
git -C "$work/dotfiles" checkout -q flake.nix

git -C "$work/dotfiles" switch -q -c topic
refuses "other branch" 'on topic, not main'
git -C "$work/dotfiles" switch -q main

git -C "$work/dotfiles" switch -q --detach
refuses detached 'detached HEAD'
git -C "$work/dotfiles" switch -q main

git -C "$work/dotfiles" commit -q --allow-empty -m mine
refuses diverged 'local commit(s) origin lacks'

printf 'ok mac-pull\n'

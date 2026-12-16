#!/usr/bin/env bash
# `mac apply --pull` fast-forwards the checkout to origin's main before it
# builds, and only when that cannot lose or mix work: it refuses another
# branch, a detached HEAD, uncommitted changes and local commits origin
# lacks, each an error (2) before anything is built. A changed macbar.json is
# the one tracked change it tolerates, unless the incoming commits change it
# too. A checkout level with origin goes on to apply. The origin is a local
# bare repository.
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
mkdir -p "$work/upstream/modules/home"
touch "$work/upstream/flake.nix"
printf 'base\n' >"$work/upstream/modules/home/macbar.json"
git -C "$work/upstream" add flake.nix modules/home/macbar.json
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
    MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" \
    MAC_HOMEBREW_TAPS="$work/no-taps" GIT_CEILING_DIRECTORIES="$work" usage_pull=true \
    bash "$task" >"$work/out" 2>&1 || status=$?
  [ "$status" -eq "$1" ] || fail "$2" "exit $status, want $1: $(cat "$work/out")"
}

upstream_commit() {
  git -C "$work/upstream" commit -q --allow-empty -m "$1"
  git -C "$work/upstream" push -q origin main
}

# The pull let apply go on: the build ran, and the only error is the stub's.
went_on() { # name
  grep -q build "$work/log" || fail "$1" "apply did not go on to build"
  if [ "$(grep -c 'error' "$work/out")" != 1 ] || ! grep -q 'nix build failed with exit 3' "$work/out"; then
    fail "$1" "an error before the build: $(cat "$work/out")"
  fi
}

# Behind: fast-forwarded, then the build runs (and the stub fails it).
start=$(git -C "$work/dotfiles" rev-parse --short HEAD)
upstream_commit one
upstream_commit two
run 2 behind
[ "$(git -C "$work/dotfiles" rev-parse HEAD)" = "$(git -C "$work/upstream" rev-parse HEAD)" ] ||
  fail behind "the checkout did not reach origin's main"
grep -qF "pulled 2 commit(s) from origin's main ($start..$(git -C "$work/upstream" rev-parse --short HEAD))" "$work/out" ||
  fail behind "$(cat "$work/out")"
went_on behind
printf 'ok behind\n'

# Level: nothing to pull, apply goes on.
run 2 level
grep -qF "the checkout is level with origin's main" "$work/out" || fail level "$(cat "$work/out")"
went_on level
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

# A dirty preferences file alone does not block --pull: the incoming commit
# touches another file, the pull fast-forwards, and the local change stays.
printf 'upstream\n' >"$work/upstream/notes.txt"
git -C "$work/upstream" add notes.txt
git -C "$work/upstream" commit -q -m three
git -C "$work/upstream" push -q origin main
printf 'local preference\n' >"$work/dotfiles/modules/home/macbar.json"
run 2 preferences
grep -qF "pulled 1 commit(s) from origin's main" "$work/out" ||
  fail preferences "$(cat "$work/out")"
went_on preferences
[ "$(git -C "$work/dotfiles" rev-parse HEAD)" = "$(git -C "$work/upstream" rev-parse HEAD)" ] ||
  fail preferences "the checkout did not reach origin's main"
[ "$(cat "$work/dotfiles/modules/home/macbar.json")" = "local preference" ] ||
  fail preferences "the local preference was lost"
git -C "$work/dotfiles" checkout -q -- modules/home/macbar.json
printf 'ok preferences\n'

# Another dirty tracked file still refuses before fetching.
printf 'local\n' >>"$work/dotfiles/flake.nix"
refuses dirty 'uncommitted changes to tracked files'
git -C "$work/dotfiles" checkout -q flake.nix

git -C "$work/dotfiles" switch -q -c topic
refuses "other branch" 'on topic, not main'
git -C "$work/dotfiles" switch -q main

git -C "$work/dotfiles" switch -q --detach
refuses detached 'detached HEAD'
git -C "$work/dotfiles" switch -q main

# In a linked worktree of the checkout, --pull names the worktree and refuses
# before fetching: it fast-forwards the checkout's main, which a worktree
# cannot have checked out.
git -C "$work/dotfiles" worktree add -q -b wt "$work/linked" 2>/dev/null
linked=$(cd "$work/linked" && pwd -P)
(cd "$work/linked" && refuses "linked worktree" "and $linked is a linked worktree of it")
git -C "$work/dotfiles" worktree remove "$work/linked"

# A dirty preferences file that an incoming commit also changes refuses at
# git's fast-forward, with the local change intact.
printf 'upstream preference\n' >"$work/upstream/modules/home/macbar.json"
git -C "$work/upstream" add modules/home/macbar.json
git -C "$work/upstream" commit -q -m four
git -C "$work/upstream" push -q origin main
printf 'local preference\n' >"$work/dotfiles/modules/home/macbar.json"
refuses "preferences conflict" 'fast-forwarding main failed'
[ "$(cat "$work/dotfiles/modules/home/macbar.json")" = "local preference" ] ||
  fail "preferences conflict" "the local preference was lost"
git -C "$work/dotfiles" checkout -q -- modules/home/macbar.json

# No refusal above pulled `four`, so this checkout is one commit behind origin
# and one ahead: a true divergence.
git -C "$work/dotfiles" commit -q --allow-empty -m mine
refuses diverged 'local commit(s) origin lacks'

printf 'ok mac-pull\n'

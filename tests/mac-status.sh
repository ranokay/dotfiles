#!/usr/bin/env bash
# mac status reads the lock age from the committer time of the last commit
# that touched flake.lock, not the file mtime: a checkout or `git restore`
# resets the mtime. A dirty lock is 0 days old; a missing lock, a repository
# with no commit touching the lock, a lock in a subdirectory of another
# repository, a git that cannot answer, and a directory that is not a
# repository are JSON null. The real task runs against fixtures through
# MAC_DOTFILES, so the machine's own checkout is never read. [#37]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/status
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

# status also sizes /nix/store; the lock age is the only field under test, so
# a stub keeps the check from walking the real store. The marker proves the
# task used it instead of a du earlier on its own PATH.
stub=$scratch/bin
mkdir -p "$stub"
printf '#!/usr/bin/env bash\ntouch "%s/du-used"\nprintf "0B\\n"\n' "$scratch" >"$stub/du"
chmod +x "$stub/du"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

task_env() { # bin-prefix dotfiles
  # MAC_NO_PROFILE_PATH keeps _lib from prepending the real Nix profile ahead
  # of the stubs; the ceiling keeps git from seeing a repository above $scratch.
  MAC_NO_PROFILE_PATH=1 GIT_CEILING_DIRECTORIES="$scratch" \
    PATH="$1:$PATH" MAC_DOTFILES="$2" bash "$task"
}

lock_age() { # bin-prefix dotfiles
  local out status=0
  out=$(usage_json=true task_env "$1" "$2") || status=$?
  [ "$status" -eq 0 ] || fail "task" "exit $status, want 0"
  printf '%s\n' "$out" | jq -c '.flake_lock_age_days'
}

expect() { # name want bin-prefix dotfiles
  local got
  got=$(lock_age "$3" "$4")
  [ "$got" = "$2" ] || fail "$1" "age $got, want $2"
}

repo=$scratch/repo
mkdir -p "$repo"
git -C "$repo" init -q
printf '{}\n' >"$repo/flake.lock"
git -C "$repo" add flake.lock
stamp=$(($(date +%s) - 3 * 86400))
GIT_AUTHOR_DATE="@$stamp +0000" GIT_COMMITTER_DATE="@$stamp +0000" \
  git -C "$repo" -c user.name=test -c user.email=test@example.com \
    -c commit.gpgsign=false commit -q -m lock

expect "committed" 3 "$stub" "$repo"
[ -f "$scratch/du-used" ] || fail "stub" "the fixture's du was shadowed"

# The human row says the same age as the JSON field.
line=$(task_env "$stub" "$repo" | sed -n 's/^flake\.lock  //p')
[ "$line" = "3 day(s) old" ] || fail "human row" "[$line], want [3 day(s) old]"

# A touched file is still three days old: the age is the commit's, not the
# mtime's.
touch "$repo/flake.lock"
expect "touched" 3 "$stub" "$repo"

printf '{"nodes":{}}\n' >"$repo/flake.lock"
expect "dirty" 0 "$stub" "$repo"

# A missing lock, a checkout that never committed the lock, and a directory
# that is not a repository are JSON null.
missing=$scratch/missing
mkdir -p "$missing"
git -C "$missing" init -q
expect "missing lock" null "$stub" "$missing"

never=$scratch/never
mkdir -p "$never"
git -C "$never" init -q
printf 'flake.lock\n' >"$never/.git/info/exclude"
printf '{}\n' >"$never/flake.lock"
# An unrelated commit proves the log is filtered to flake.lock: without the
# pathspec, its age would come from this commit instead of staying null.
printf 'unrelated\n' >"$never/other"
git -C "$never" add other
git -C "$never" -c user.name=test -c user.email=test@example.com \
  -c commit.gpgsign=false commit -q -m other
expect "no commit touches the lock" null "$stub" "$never"

plain=$scratch/plain
mkdir -p "$plain"
printf '{}\n' >"$plain/flake.lock"
expect "not a repository" null "$stub" "$plain"

# A lock in a subdirectory of another repository is not that repository's.
nested=$scratch/nested
mkdir -p "$nested/sub"
git -C "$nested" init -q
printf '{}\n' >"$nested/flake.lock"
git -C "$nested" add flake.lock
GIT_AUTHOR_DATE="@$stamp +0000" GIT_COMMITTER_DATE="@$stamp +0000" \
  git -C "$nested" -c user.name=test -c user.email=test@example.com \
    -c commit.gpgsign=false commit -q -m lock
printf '{}\n' >"$nested/sub/flake.lock"
expect "subdirectory of a repository" null "$stub" "$nested/sub"

# A committer date in the future clamps to 0, like the generation ages.
future=$scratch/future
mkdir -p "$future"
git -C "$future" init -q
printf '{}\n' >"$future/flake.lock"
git -C "$future" add flake.lock
ahead=$(($(date +%s) + 5 * 86400))
GIT_AUTHOR_DATE="@$ahead +0000" GIT_COMMITTER_DATE="@$ahead +0000" \
  git -C "$future" -c user.name=test -c user.email=test@example.com \
    -c commit.gpgsign=false commit -q -m future
expect "future commit clamps to zero" 0 "$stub" "$future"

# A git that cannot answer: a stub that exits 127, ahead of the real one.
nogit=$scratch/nogit
mkdir -p "$nogit"
printf '#!/usr/bin/env bash\nexit 127\n' >"$nogit/git"
chmod +x "$nogit/git"
expect "git unavailable (127)" null "$nogit:$stub" "$repo"

# A git that answers with junk must not crash the age arithmetic.
badgit=$scratch/badgit
mkdir -p "$badgit"
cat >"$badgit/git" <<EOF
#!/usr/bin/env bash
case "\$*" in
  *rev-parse*) printf '%s\n' "$(cd "$repo" && pwd -P)" ;;
  *status*) ;;
  *log*) printf 'not-a-timestamp\n' ;;
esac
EOF
chmod +x "$badgit/git"
expect "non-numeric git output" null "$badgit:$stub" "$repo"

printf 'ok mac status lock age\n'

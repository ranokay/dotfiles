#!/usr/bin/env bash
# mac updates lists the open ci/update-* PRs with their check state and asks
# GitHub how many of main's commits the running system lacks. gh is a stub
# (MAC_GH): STUB_PRS is what `gh pr list` prints or "fail", STUB_AHEAD what
# the compare API answers or "fail", and STUB_CHECKOUT_AHEAD its answer for
# the commit STUB_HEAD, the checkout's HEAD. Offline or signed out, both values are
# null and the task exits 2; a gh that succeeds with no output lists none, and
# a commit GitHub does not know counts nothing. [#82]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/updates
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

gh=$scratch/gh
cat >"$gh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$scratch/gh-calls"
case "\$1" in
  pr)
    [ "\$STUB_PRS" != fail ] || exit 1
    printf '%s\n' "\$STUB_PRS"
    ;;
  api)
    ahead=\$STUB_AHEAD
    case "\$2" in
      *"/compare/\${STUB_HEAD:-none}..."*) ahead=\${STUB_CHECKOUT_AHEAD:-\$STUB_AHEAD} ;;
    esac
    [ "\$ahead" != fail ] || exit 1
    printf '%s\n' "\$ahead"
    ;;
esac
EOF
chmod +x "$gh"

repo=$scratch/repo
mkdir -p "$repo"
git -C "$repo" init -q
git -C "$repo" remote add origin git@github.com:owner/dotfiles.git

running=$scratch/running
mkdir -p "$running"
commit=0123456789abcdef0123456789abcdef01234567
printf '{"configurationRevision":"%s"}\n' "$commit" >"$running/darwin-version.json"

run() { # json(true|false) → prints output, sets $code; runs in RUN_DIR, else $scratch
  rm -f "$scratch/gh-calls"
  code=0
  # The ceiling keeps git from reading a repository above $scratch.
  out=$(cd "${RUN_DIR:-$scratch}" && usage_json=$1 MAC_NO_PROFILE_PATH=1 NO_COLOR=1 MAC_GH="$gh" \
    GIT_CEILING_DIRECTORIES="$scratch" MAC_DOTFILES="$repo" MAC_RUNNING_SYSTEM="$running" \
    bash "$task" 2>"$scratch/stderr") || code=$?
}

expect() { # name want-code want-json
  run true
  [ "$code" = "$2" ] || fail "$1" "exit $code, want $2"
  local got
  got=$(printf '%s\n' "$out" | jq -c .)
  [ "$got" = "$3" ] || fail "$1" "$got, want $3"
}

check_run() { # status conclusion
  printf '{"__typename":"CheckRun","status":"%s","conclusion":"%s"}' "$1" "$2"
}
pr() { # number branch mergeable checks-json
  printf '{"number":%s,"title":"Update %s","url":"https://github.com/owner/dotfiles/pull/%s","headRefName":"%s","mergeable":"%s","statusCheckRollup":%s}' \
    "$1" "$2" "$1" "$2" "$3" "$4"
}

STUB_PRS='[]' STUB_AHEAD=0
export STUB_PRS STUB_AHEAD
expect "nothing waiting" 0 '{"prs":[],"commits_behind_main":0,"checkout_behind_main":null}'
grep -qx "pr list -R owner/dotfiles --state open --limit 100 --json number,title,url,headRefName,mergeable,statusCheckRollup" "$scratch/gh-calls" ||
  fail "origin" "gh did not list owner/dotfiles: $(cat "$scratch/gh-calls")"
grep -qx "api repos/owner/dotfiles/compare/$commit...main --jq .ahead_by" "$scratch/gh-calls" ||
  fail "compare" "gh did not compare the running commit with main"

# Only ci/update-* branches count. Checks still running are pending, a failed
# one wins over a running one, and no checks at all is pending too.
STUB_PRS="[$(pr 90 ci/update-flake-inputs CONFLICTING "[$(check_run IN_PROGRESS '')]"),
  $(pr 89 ci/update-llm-agents MERGEABLE "[$(check_run COMPLETED SUCCESS),$(check_run COMPLETED SKIPPED),{\"__typename\":\"StatusContext\",\"state\":\"SUCCESS\"}]"),
  $(pr 91 feat/other MERGEABLE '[]')]"
STUB_AHEAD=3
expect "updates waiting" 1 '{"prs":[{"number":89,"title":"Update ci/update-llm-agents","url":"https://github.com/owner/dotfiles/pull/89","branch":"ci/update-llm-agents","checks":"passing","mergeable":true},{"number":90,"title":"Update ci/update-flake-inputs","url":"https://github.com/owner/dotfiles/pull/90","branch":"ci/update-flake-inputs","checks":"pending","mergeable":false}],"commits_behind_main":3,"checkout_behind_main":null}'

run false
want=$'update PR   #89 Update ci/update-llm-agents: checks passing\nupdate PR   #90 Update ci/update-flake-inputs: checks pending\nmain        3 commit(s) not applied\ncheckout    unknown (no commit checked out)'
[ "$out" = "$want" ] || fail "text output" "[$out], want [$want]"

STUB_PRS="[$(pr 92 ci/update-llm-agents UNKNOWN "[$(check_run IN_PROGRESS ''),$(check_run COMPLETED FAILURE)]"),
  $(pr 93 ci/update-flake-inputs MERGEABLE '[]')]"
STUB_AHEAD=0
expect "failed and checkless" 1 '{"prs":[{"number":92,"title":"Update ci/update-llm-agents","url":"https://github.com/owner/dotfiles/pull/92","branch":"ci/update-llm-agents","checks":"failing","mergeable":null},{"number":93,"title":"Update ci/update-flake-inputs","url":"https://github.com/owner/dotfiles/pull/93","branch":"ci/update-flake-inputs","checks":"pending","mergeable":true}],"commits_behind_main":0,"checkout_behind_main":null}'

# A gh that succeeds but prints nothing lists no PRs, unlike a failed one.
STUB_PRS=''
expect "empty answer" 0 '{"prs":[],"commits_behind_main":0,"checkout_behind_main":null}'

# Offline or signed out: unknown, never an empty list.
STUB_PRS=fail
expect "offline" 2 '{"prs":null,"commits_behind_main":null,"checkout_behind_main":null}'
grep -q 'offline, or gh is signed out' "$scratch/stderr" || fail "offline" "no warning on stderr"
run false
[ "$out" = $'update PRs  unknown\nmain        unknown\ncheckout    unknown' ] || fail "offline text" "[$out]"

# A commit GitHub has never seen, and a system with no recorded revision,
# count nothing; the PR list still decides the exit code.
STUB_PRS='[]' STUB_AHEAD=fail
expect "unknown to GitHub" 0 '{"prs":[],"commits_behind_main":null,"checkout_behind_main":null}'
run false
[ "$out" = $'update PRs  none open\nmain        unknown (GitHub does not know commit 0123456)\ncheckout    unknown (no commit checked out)' ] ||
  fail "unknown to GitHub text" "[$out]"
STUB_PRS="[$(pr 94 ci/update-llm-agents MERGEABLE "[$(check_run COMPLETED SUCCESS)]")]"
expect "unknown to GitHub with a PR" 1 '{"prs":[{"number":94,"title":"Update ci/update-llm-agents","url":"https://github.com/owner/dotfiles/pull/94","branch":"ci/update-llm-agents","checks":"passing","mergeable":true}],"commits_behind_main":null,"checkout_behind_main":null}'
run false
[ "$out" = $'update PR   #94 Update ci/update-llm-agents: checks passing\nmain        unknown (GitHub does not know commit 0123456)\ncheckout    unknown (no commit checked out)' ] ||
  fail "unknown to GitHub with a PR text" "[$out]"
STUB_PRS='[]'
printf '{"configurationRevision":"%s-dirty"}\n' "$commit" >"$running/darwin-version.json"
STUB_AHEAD=2
expect "dirty build" 1 '{"prs":[],"commits_behind_main":2,"checkout_behind_main":null}'
grep -q "compare/$commit\.\.\.main" "$scratch/gh-calls" || fail "dirty build" "compared the -dirty revision"
printf '{"darwinLabel":"27.05.0"}\n' >"$running/darwin-version.json"
expect "no recorded revision" 0 '{"prs":[],"commits_behind_main":null,"checkout_behind_main":null}'
grep -q '^api ' "$scratch/gh-calls" && fail "no recorded revision" "compared without a revision"
run false
[ "$out" = $'update PRs  none open\nmain        unknown (the running system has no recorded revision)\ncheckout    unknown (no commit checked out)' ] ||
  fail "no recorded revision text" "[$out]"
# A recorded value that is not a commit id never reaches the compare URL.
printf '{"configurationRevision":"../../pulls"}\n' >"$running/darwin-version.json"
expect "not a commit id" 0 '{"prs":[],"commits_behind_main":null,"checkout_behind_main":null}'
grep -q '^api ' "$scratch/gh-calls" && fail "not a commit id" "put the value in the compare URL"

# Each GitHub URL form names the same repository.
for url in https://github.com/owner/dotfiles.git ssh://git@github.com/owner/dotfiles.git https://github.com/owner/dotfiles; do
  git -C "$repo" remote set-url origin "$url"
  expect "origin $url" 0 '{"prs":[],"commits_behind_main":null,"checkout_behind_main":null}'
  grep -q '^pr list -R owner/dotfiles ' "$scratch/gh-calls" || fail "origin $url" "gh did not list owner/dotfiles"
done

# An origin that is not on GitHub is an error, like being offline.
git -C "$repo" remote set-url origin https://example.com/owner/dotfiles.git
expect "origin not on GitHub" 2 '{"prs":null,"commits_behind_main":null,"checkout_behind_main":null}'
[ ! -e "$scratch/gh-calls" ] || fail "origin not on GitHub" "gh ran"
grep -q 'origin is not a GitHub repository' "$scratch/stderr" || fail "origin not on GitHub" "no warning on stderr"

# The checkout's own lag: GitHub compares its HEAD with main, the count
# `mac apply --pull` would bring in. Every case above runs in a repository
# with no commit, so HEAD does not resolve and the value is null there.
git -C "$repo" remote set-url origin git@github.com:owner/dotfiles.git
printf '{"configurationRevision":"%s"}\n' "$commit" >"$running/darwin-version.json"
git -C "$repo" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false \
  commit -q --allow-empty -m one
STUB_HEAD=$(git -C "$repo" rev-parse HEAD)
export STUB_HEAD STUB_CHECKOUT_AHEAD
# Distinct answers for the two compares prove each field reads its own.
STUB_PRS='[]' STUB_AHEAD=2 STUB_CHECKOUT_AHEAD=5
expect "checkout behind" 1 '{"prs":[],"commits_behind_main":2,"checkout_behind_main":5}'
grep -qx "api repos/owner/dotfiles/compare/$commit...main --jq .ahead_by" "$scratch/gh-calls" ||
  fail "checkout behind" "gh did not compare the running commit with main"
grep -qx "api repos/owner/dotfiles/compare/$STUB_HEAD...main --jq .ahead_by" "$scratch/gh-calls" ||
  fail "checkout behind" "gh did not compare the checkout's HEAD with main"
run false
[ "$out" = $'update PRs  none open\nmain        2 commit(s) not applied\ncheckout    5 commit(s) behind main; mac apply --pull' ] ||
  fail "checkout behind text" "[$out]"

# A checkout behind main alone is reason enough to exit 1.
STUB_AHEAD=0 STUB_CHECKOUT_AHEAD=1
expect "only the checkout behind" 1 '{"prs":[],"commits_behind_main":0,"checkout_behind_main":1}'

STUB_AHEAD=3 STUB_CHECKOUT_AHEAD=0
expect "checkout level" 1 '{"prs":[],"commits_behind_main":3,"checkout_behind_main":0}'
run false
[ "$out" = $'update PRs  none open\nmain        3 commit(s) not applied\ncheckout    not behind main' ] ||
  fail "checkout level text" "[$out]"
STUB_AHEAD=0
expect "all level" 0 '{"prs":[],"commits_behind_main":0,"checkout_behind_main":0}'

# A checkout commit GitHub has never seen counts nothing, and offline both
# counts are unknown even with a commit checked out.
STUB_CHECKOUT_AHEAD=fail
expect "checkout unknown to GitHub" 0 '{"prs":[],"commits_behind_main":0,"checkout_behind_main":null}'
run false
[ "$out" = $'update PRs  none open\nmain        applied\ncheckout    unknown (GitHub does not know commit '"${STUB_HEAD:0:7}"')' ] ||
  fail "checkout unknown to GitHub text" "[$out]"
STUB_PRS=fail STUB_CHECKOUT_AHEAD=0
expect "offline with a commit" 2 '{"prs":null,"commits_behind_main":null,"checkout_behind_main":null}'

# In a linked worktree the checkout is the worktree, and `mac apply --pull`
# refuses there, so the advice names git instead.
: >"$repo/flake.nix"
git -C "$repo" add flake.nix
git -C "$repo" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false \
  commit -q -m flake
git -C "$repo" worktree add -q --detach "$scratch/linked" 2>/dev/null
STUB_HEAD=$(git -C "$scratch/linked" rev-parse HEAD)
export STUB_HEAD
STUB_PRS='[]' STUB_AHEAD=0 STUB_CHECKOUT_AHEAD=4
RUN_DIR=$scratch/linked run false
[ "$code" = 1 ] || fail "worktree behind" "exit $code, want 1"
[ "$out" = $'update PRs  none open\nmain        applied\ncheckout    4 commit(s) behind main; update this worktree\'s branch with git' ] ||
  fail "worktree behind text" "[$out]"
# Level, a worktree reads as any level checkout, with no --pull hint.
STUB_CHECKOUT_AHEAD=0
RUN_DIR=$scratch/linked run false
[ "$code" = 0 ] || fail "worktree level" "exit $code, want 0"
[ "$out" = $'update PRs  none open\nmain        applied\ncheckout    not behind main' ] ||
  fail "worktree level text" "[$out]"

printf 'ok mac updates\n'

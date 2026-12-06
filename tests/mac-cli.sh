#!/usr/bin/env bash
# The `mac` program (ADR 0010) against fixture tasks and a stub mise: help is
# generated from every visible task's #MISE description and #USAGE flags, a
# command forwards to `mise run mac:<command> -- …`, an unknown or hidden one
# exits 2, and the repo copy wins inside the repository unless MAC_TASKS names
# another. The real task headers must produce a line per task. Color follows
# _lib's rule: never with NO_COLOR or a pipe, always with CLICOLOR_FORCE
# unless NO_COLOR is set.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
mac=$here/../modules/home/mac-cli.sh
lib=$here/../mise-tasks/mac/_lib
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

esc=$'\033'

mkdir -p "$scratch/tasks" "$scratch/bin" "$scratch/dotfiles/mise-tasks/mac" "$scratch/elsewhere"
cat >"$scratch/tasks/doctor" <<'EOF'
#!/usr/bin/env bash
#MISE description="Audit the machine"
#USAGE flag "--json" help="Machine-readable output"
EOF
cat >"$scratch/tasks/status" <<'EOF'
#!/usr/bin/env bash
#MISE description="Show the generation"
EOF
cat >"$scratch/tasks/_lib" <<'EOF'
#MISE description="Shared helpers"
#MISE hide=true
EOF
# A hidden task with a name mac would accept: only the header hides it.
cat >"$scratch/tasks/hidden-task" <<'EOF'
#MISE description="Not for people"
#MISE hide=true
EOF
# A visible task whose name mac rejects: help must not offer it.
cat >"$scratch/tasks/Bad_Name" <<'EOF'
#MISE description="Not a command"
EOF
cp "$scratch/tasks/status" "$scratch/dotfiles/mise-tasks/mac/repo-only"
cat >"$scratch/bin/mise" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$scratch/mise-args"
EOF
chmod +x "$scratch/bin/mise"

export PATH="$scratch/bin:$PATH" MAC_TASKS="$scratch/tasks" MAC_DOTFILES="$scratch/dotfiles"
unset NO_COLOR CLICOLOR_FORCE
cd "$scratch/elsewhere"

run() { bash "$mac" "$@"; }

name="no arguments lists every visible task"
out=$(run) || fail "$name" "exited $?"
for want in "doctor    Audit the machine" "--json           Machine-readable output" "status    Show the generation"; do
  [[ $out == *"$want"* ]] || fail "$name" "missing '$want' in: $out"
done
[[ $out != *"Shared helpers"* ]] || fail "$name" "listed the hidden _lib"
[[ $out != *"Not for people"* ]] || fail "$name" "listed hidden-task"
[[ $out != *"Not a command"* ]] || fail "$name" "listed Bad_Name, which mac rejects"
[[ $out != *repo-only* ]] || fail "$name" "listed the repo copy outside the repository"
[[ $out != *"$esc"* ]] || fail "$name" "escape codes in piped output"
printf 'ok %s\n' "$name"

name="help, -h and --help print the same help"
for arg in help -h --help; do
  [ "$(run "$arg")" = "$out" ] || fail "$name" "mac $arg differs"
done
printf 'ok %s\n' "$name"

name="a command forwards to mise with its arguments"
run doctor --json || fail "$name" "exited $?"
[ "$(cat "$scratch/mise-args")" = "run mac:doctor -- --json" ] ||
  fail "$name" "mise got '$(cat "$scratch/mise-args")'"
printf 'ok %s\n' "$name"

name="unknown, hidden and malformed commands exit 2"
rm -f "$scratch/mise-args"
for arg in nope _lib hidden-task Bad_Name ../tasks/doctor DOCTOR; do
  status=0
  err=$(run "$arg" 2>&1 >/dev/null) || status=$?
  [ "$status" -eq 2 ] || fail "$name" "mac $arg exited $status"
  [[ $err == "mac: unknown command: $arg"*"usage: mac"* ]] || fail "$name" "mac $arg printed: $err"
done
[ ! -e "$scratch/mise-args" ] || fail "$name" "mise ran for an unknown command"
printf 'ok %s\n' "$name"

# The installed program has no MAC_TASKS; inside the repository it reads the
# repo copy, with or without a trailing slash on the checkout's path.
in_repo() { (cd "$scratch/dotfiles" && env -u MAC_TASKS "$@" bash "$mac" "${args[@]}"); }

name="inside the repository the repo copy wins"
args=()
out=$(in_repo) || fail "$name" "exited $?"
[[ $out == *"repo-only"* ]] || fail "$name" "missing the repo task: $out"
[[ $out != *"doctor"* ]] || fail "$name" "listed the global tasks inside the repository"
args=(repo-only)
in_repo || fail "$name" "repo-only exited $?"
[ "$(cat "$scratch/mise-args")" = "run mac:repo-only --" ] || fail "$name" "mise got '$(cat "$scratch/mise-args")'"
args=()
out=$(in_repo MAC_DOTFILES="$scratch/dotfiles/") || fail "$name" "exited $? with a trailing slash"
[[ $out == *"repo-only"* ]] || fail "$name" "a trailing slash on MAC_DOTFILES hid the repo copy: $out"
printf 'ok %s\n' "$name"

name="an explicit MAC_TASKS wins inside the repository"
out=$(cd "$scratch/dotfiles" && run) || fail "$name" "exited $?"
[[ $out == *"doctor"* && $out != *"repo-only"* ]] || fail "$name" "did not read MAC_TASKS: $out"
printf 'ok %s\n' "$name"

name="a missing task directory is an error naming it"
status=0
err=$(MAC_TASKS=$scratch/none run doctor 2>&1 >/dev/null) || status=$?
[ "$status" -eq 2 ] || fail "$name" "exited $status, want 2"
[[ $err == "mac: no tasks at $scratch/none;"* ]] || fail "$name" "printed: $err"
printf 'ok %s\n' "$name"

name="the real task headers"
out=$(MAC_TASKS=$here/../mise-tasks/mac run) || fail "$name" "exited $?"
for file in "$here"/../mise-tasks/mac/*; do
  task=${file##*/}
  if grep -q '^#MISE hide=true' "$file"; then
    [[ $out != *"$(printf '%-9s' "$task") "* ]] || fail "$name" "listed hidden $task"
    continue
  fi
  description=$(sed -n 's/^#MISE description="\(.*\)"$/\1/p' "$file")
  [ -n "$description" ] || fail "$name" "$task has no #MISE description"
  [[ $out == *"$(printf '%-9s' "$task") $description"* ]] || fail "$name" "no line for $task"
done
printf 'ok %s\n' "$name"

name="color follows NO_COLOR and CLICOLOR_FORCE"
[[ $(CLICOLOR_FORCE=1 run) == *"${esc}[1mdoctor"* ]] || fail "$name" "no bold with CLICOLOR_FORCE"
[[ $(NO_COLOR=1 CLICOLOR_FORCE=1 run) != *"$esc"* ]] || fail "$name" "escape codes with NO_COLOR"
paint() { bash -c '. "$1"; paint 1 "$2" text; warning text 2>&1' _ "$lib" "$1"; }
[ "$(CLICOLOR_FORCE=1 paint ok)" = "${esc}[32mtext${esc}[0m${esc}[33mwarning:${esc}[0m text" ] ||
  fail "$name" "_lib painted '$(CLICOLOR_FORCE=1 paint ok)'"
[ "$(paint ok)" = "textwarning: text" ] || fail "$name" "_lib painted a pipe: '$(paint ok)'"
[ "$(NO_COLOR=1 CLICOLOR_FORCE=1 paint fail)" = "textwarning: text" ] ||
  fail "$name" "_lib painted with NO_COLOR"
lib_call() { bash -c '. "$1"; shift; "$@"' _ "$lib" "$@"; }
[ "$(CLICOLOR_FORCE=1 lib_call section head)" = "${esc}[1mhead${esc}[0m" ] ||
  fail "$name" "section printed '$(CLICOLOR_FORCE=1 lib_call section head)'"
# A style paint does not know prints plain, never as a bold header.
[ "$(CLICOLOR_FORCE=1 lib_call paint 1 skip text)" = text ] ||
  fail "$name" "an unknown style painted '$(CLICOLOR_FORCE=1 lib_call paint 1 skip text)'"
printf 'ok %s\n' "$name"

name="--commands and --flags list what help shows"
[ "$(run --commands)" = "$(printf 'doctor\tAudit the machine\nstatus\tShow the generation')" ] ||
  fail "$name" "--commands printed '$(run --commands)'"
[ "$(run --flags doctor)" = "$(printf -- '--json\tMachine-readable output')" ] ||
  fail "$name" "--flags doctor printed '$(run --flags doctor)'"
[ -z "$(run --flags status)" ] || fail "$name" "--flags status printed '$(run --flags status)'"
for args in "--flags" "--flags nope" "--flags _lib" "--flags hidden-task" "--flags doctor status"; do
  status=0
  # shellcheck disable=SC2086 # each row is several arguments
  run $args >/dev/null 2>&1 || status=$?
  [ "$status" -eq 2 ] || fail "$name" "mac $args exited $status, want 2"
done
printf 'ok %s\n' "$name"

# The completion asks the program, so a stub _describe sees exactly what
# --commands and --flags print.
name="zsh completion offers commands, then a command's flags"
zsh -n "$here/../modules/home/mac-completion.zsh" || fail "$name" "zsh -n failed"
mkdir -p "$scratch/fpath"
cp "$here/../modules/home/mac-completion.zsh" "$scratch/fpath/_mac"
cat >"$scratch/bin/mac" <<EOF
#!/usr/bin/env bash
exec bash "$mac" "\$@"
EOF
chmod +x "$scratch/bin/mac"
complete() { # words...
  # shellcheck disable=SC2016 # zsh expands these, not bash
  zsh -fc 'fpath=("$1" $fpath); autoload -Uz _mac
    _describe() { print -rl -- "${(@P)4}"; }
    shift; words=("$@"); CURRENT=$#; _mac' _ "$scratch/fpath" "$@"
}
[ "$(complete mac "")" = "$(printf 'doctor:Audit the machine\nstatus:Show the generation')" ] ||
  fail "$name" "commands: '$(complete mac "")'"
[ "$(complete mac doctor "")" = "--json:Machine-readable output" ] ||
  fail "$name" "flags: '$(complete mac doctor "")'"
printf 'ok %s\n' "$name"

printf 'ok mac-cli\n'

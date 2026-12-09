#!/usr/bin/env bash
# mac — runs the task file for `mac <command> [flags]` and prints help
# generated from each task's #MISE description and #USAGE flags (ADR 0010).
# Inside a linked git worktree of the checkout, that worktree's tasks run.
# It sets the usage_* variables `mise run mac:<command>` would, so the task
# sees the same input; running the file itself keeps mise's "ERROR task
# failed" line off every non-zero exit, which for drift (1) is no error. It
# is a program, not a shell function, so bash, agents and scripts can run it. The task files are Home Manager's links in
# ~/.config/mise/tasks/mac; inside the repository mise runs the repo copy, so
# help and the command check read that copy there too. MAC_TASKS and
# MAC_DOTFILES are the fixture's stand-ins (tests/mac-cli.sh); an explicit
# MAC_TASKS always wins. mac-completion.zsh picks the same directory.
set -euo pipefail

dotfiles=${MAC_DOTFILES:-$HOME/dotfiles}
dotfiles=${dotfiles%/}
tasks=${XDG_CONFIG_HOME:-$HOME/.config}/mise/tasks/mac
# The root of the linked git worktree the current directory is in, when it
# belongs to the given checkout's repository, is not that checkout and holds
# a flake. _lib has the same function, which tests/mac-cli.sh holds
# identical, and calls it with the same checkout, so the tasks mac runs read
# and build the directory they come from. A checkout without a flake ends it
# before any git runs; git paths are physical, so symlinks compare equal.
# Without git on PATH there is no worktree, and ~/dotfiles' tasks run.
linked_worktree() { # checkout
  local top common home_top home_common
  [ -n "$1" ] && [ -f "$1/flake.nix" ] || return 1
  home_common=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  home_top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 1
  common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  top=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  [ -n "$common" ] && [ "$common" = "$home_common" ] && [ "$top" != "$home_top" ] &&
    [ -f "$top/flake.nix" ] || return 1
  printf '%s\n' "$top"
}
case $PWD/ in
  "$dotfiles"/*) if [ -d "$dotfiles/mise-tasks/mac" ]; then tasks=$dotfiles/mise-tasks/mac; fi ;;
  *)
    if worktree=$(linked_worktree "$dotfiles") && [ -d "$worktree/mise-tasks/mac" ]; then
      tasks=$worktree/mise-tasks/mac
    fi
    ;;
esac
tasks=${MAC_TASKS:-$tasks}
if [ ! -d "$tasks" ]; then
  printf 'mac: no tasks at %s; Home Manager links them, and inside %s the repo copy is used\n' \
    "$tasks" "$dotfiles" >&2
  exit 2
fi

# The same rule as the tasks' _lib: color only on a terminal, never with
# NO_COLOR, always with CLICOLOR_FORCE.
bold() {
  if [ -z "${NO_COLOR:-}" ] && { [ "${CLICOLOR_FORCE:-0}" != 0 ] || [ -t 1 ]; }; then
    printf '\033[1m%s\033[0m' "$1"
  else
    printf '%s' "$1"
  fi
}

hidden() { grep -q '^#MISE hide=true' "$1"; }

# A command is a visible task file with a name mise and this program accept.
known() {
  [[ $1 =~ ^[a-z][a-z0-9-]*$ ]] && [ -f "$tasks/$1" ] && ! hidden "$tasks/$1"
}

# "name<TAB>description" per command: what help prints and what the zsh
# completion reads through `mac --commands`, so neither parses headers alone.
commands() {
  local file
  for file in "$tasks"/*; do
    known "${file##*/}" || continue
    printf '%s\t%s\n' "${file##*/}" "$(sed -n 's/^#MISE description="\(.*\)"$/\1/p' "$file")"
  done
}

# "flag<TAB>help" per #USAGE flag of a command (`mac --flags <command>`).
flags() {
  sed -n 's/^#USAGE flag "\([^"]*\)" help="\(.*\)"$/\1\t\2/p' "$tasks/$1"
}

# One command's usage line and flags, for `mac <command> --help` and a
# rejected flag.
command_help() {
  local flag text
  printf 'usage: mac %s' "$1"
  while IFS=$'\t' read -r flag text; do printf ' [%s]' "$flag"; done < <(flags "$1")
  printf '\n\n'
  while IFS=$'\t' read -r flag text; do
    printf '  %-16s %s\n' "$flag" "$text"
  done < <(flags "$1")
}

usage() {
  local name description flag text
  printf '%s — deterministic macOS management\n\n' "$(bold mac)"
  printf 'usage: mac <command> [flags]\n\n'
  while IFS=$'\t' read -r name description; do
    printf '  %s %s\n' "$(bold "$(printf '%-9s' "$name")")" "$description"
    while IFS=$'\t' read -r flag text; do
      printf '            %-16s %s\n' "$flag" "$text"
    done < <(flags "$name")
  done < <(commands)
}

if [ $# -eq 0 ]; then
  usage
  exit 0
fi
command=$1
shift
case $command in
  help | -h | --help)
    usage
    exit 0
    ;;
  --commands)
    commands
    exit 0
    ;;
  --flags)
    if [ $# -ne 1 ] || ! known "$1"; then
      printf 'mac: --flags takes one command\n' >&2
      exit 2
    fi
    flags "$1"
    exit 0
    ;;
esac
if ! known "$command"; then
  printf 'mac: unknown command: %s\n\n' "$command" >&2
  usage >&2
  exit 2
fi
# Every #USAGE flag is an on/off switch, set as mise sets it: usage_ and the
# flag without its leading dashes, each other non-alphanumeric as _, to
# "true". A declared flag wins over -h and --help; anything else is refused
# before the task runs.
declared=()
while IFS=$'\t' read -r flag _; do declared+=("$flag"); done < <(flags "$command")
is_declared() {
  local flag
  for flag in ${declared[@]+"${declared[@]}"}; do
    [ "$flag" = "$1" ] && return 0
  done
  return 1
}
while [ $# -gt 0 ]; do
  arg=$1
  shift
  if ! is_declared "$arg"; then
    case $arg in
      -h | --help)
        command_help "$command"
        exit 0
        ;;
      # `mise run`'s separator, skipped for scripts written for it; what
      # follows must still be declared flags, as every task takes only flags.
      --) continue ;;
    esac
    printf 'mac %s: unknown argument: %s\n\n' "$command" "$arg" >&2
    command_help "$command" >&2
    exit 2
  fi
  name=${arg#"${arg%%[!-]*}"}
  export "usage_${name//[^a-zA-Z0-9]/_}=true"
done
if [ ! -x "$tasks/$command" ]; then
  printf 'mac %s: %s is not executable\n' "$command" "$tasks/$command" >&2
  exit 2
fi
exec "$tasks/$command"

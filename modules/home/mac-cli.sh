#!/usr/bin/env bash
# mac — forwards `mac <command> …` to `mise run mac:<command> -- …` and prints
# help generated from each task's #MISE description and #USAGE flags
# (ADR 0010). It is a program, not a shell function, so bash, agents and
# scripts can run it. The task files are Home Manager's links in
# ~/.config/mise/tasks/mac; inside the repository mise runs the repo copy, so
# help and the command check read that copy there too. MAC_TASKS and
# MAC_DOTFILES are the fixture's stand-ins (tests/mac-cli.sh); an explicit
# MAC_TASKS always wins. mac-completion.zsh picks the same directory.
set -euo pipefail

dotfiles=${MAC_DOTFILES:-$HOME/dotfiles}
dotfiles=${dotfiles%/}
tasks=${XDG_CONFIG_HOME:-$HOME/.config}/mise/tasks/mac
case $PWD/ in
  "$dotfiles"/*) if [ -d "$dotfiles/mise-tasks/mac" ]; then tasks=$dotfiles/mise-tasks/mac; fi ;;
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

usage() {
  local file name description flag text
  printf '%s — deterministic macOS management\n\n' "$(bold mac)"
  printf 'usage: mac <command> [flags]\n\n'
  for file in "$tasks"/*; do
    [ -f "$file" ] || continue
    hidden "$file" && continue
    name=${file##*/}
    description=$(sed -n 's/^#MISE description="\(.*\)"$/\1/p' "$file")
    printf '  %s %s\n' "$(bold "$(printf '%-9s' "$name")")" "$description"
    while IFS=$'\t' read -r flag text; do
      printf '            %-16s %s\n' "$flag" "$text"
    done < <(sed -n 's/^#USAGE flag "\([^"]*\)" help="\(.*\)"$/\1\t\2/p' "$file")
  done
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
esac
if [[ ! $command =~ ^[a-z][a-z0-9-]*$ ]] || [ ! -f "$tasks/$command" ] || hidden "$tasks/$command"; then
  printf 'mac: unknown command: %s\n\n' "$command" >&2
  usage >&2
  exit 2
fi
exec mise run "mac:$command" -- "$@"

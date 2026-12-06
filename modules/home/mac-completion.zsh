#compdef mac
# Completes `mac` from the task files the program reads: commands with their
# #MISE description, then that task's #USAGE flags (ADR 0010).
local dotfiles=${MAC_DOTFILES:-$HOME/dotfiles}
local tasks=${XDG_CONFIG_HOME:-$HOME/.config}/mise/tasks/mac
if [[ $PWD/ == $dotfiles/* && -d $dotfiles/mise-tasks/mac ]]; then
  tasks=$dotfiles/mise-tasks/mac
fi

local file line flag text
local -a entries
if (( CURRENT == 2 )); then
  for file in $tasks/*(N-.); do
    grep -q '^#MISE hide=true' $file && continue
    line=$(sed -n 's/^#MISE description="\(.*\)"$/\1/p' $file)
    entries+=("${file:t}:$line")
  done
  _describe -t commands 'mac command' entries
else
  file=$tasks/$words[2]
  [[ -f $file ]] || return 1
  while IFS=$'\t' read -r flag text; do
    entries+=("${flag//:/\\:}:$text")
  done < <(sed -n 's/^#USAGE flag "\([^"]*\)" help="\(.*\)"$/\1\t\2/p' $file)
  _describe -t flags 'flag' entries
fi

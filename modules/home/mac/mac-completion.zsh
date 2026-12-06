#compdef mac
# Completes `mac` from the program itself (ADR 0010): `mac --commands` lists
# the commands help shows, `mac --flags <command>` that command's #USAGE
# flags. The program picks the task directory, so completion never disagrees
# with dispatch.
local name text
local -a entries
if (( CURRENT == 2 )); then
  while IFS=$'\t' read -r name text; do
    entries+=("$name:$text")
  done < <(mac --commands 2>/dev/null)
  _describe -t commands 'mac command' entries
else
  while IFS=$'\t' read -r name text; do
    entries+=("${name//:/\\:}:$text")
  done < <(mac --flags "$words[2]" 2>/dev/null)
  _describe -t flags 'flag' entries
fi

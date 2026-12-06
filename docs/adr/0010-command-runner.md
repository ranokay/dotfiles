# mise is the command runner

Status: Accepted

## Context

`mac` is a 314-line hand-written bash dispatcher packaged with
`writeShellApplication`; its usage text, argument parsing and help are custom
code, and it is a second runner beside mise. The `switch` task in `mise.toml`
duplicates `mac apply`.

## Decision

mise is the only command runner. The `mac` subcommands become file tasks under
`mise-tasks/mac/` (apply, diff, status, update, rollback, doctor, clean,
manual, restore), with arguments declared by `#USAGE` comments.
Home Manager links those files to `~/.config/mise/tasks/mac/`, so
`mise run mac:apply` works in every directory; inside this repository the repo
copy wins. A small program named `mac` forwards its first argument to the
matching task and prints help generated from each task's `#MISE description`
and `#USAGE` flags; its zsh completion asks the program for the same lists
(`mac --commands`, `mac --flags <command>`). It holds no
command logic, so it is not a second runner. Exit codes stay 0 clean, 1 drift,
2 error, and status, diff and doctor keep stable JSON.

Output is plain unless a terminal reads it: color only on a terminal, never
with `NO_COLOR`, always with `CLICOLOR_FORCE`. gum is used only where it adds
behavior, and only at a terminal: `gum confirm` for the Homebrew cleanup
prompt, `gum spin` around `nix flake update`, and `gum choose` to pick any
generation in `mac rollback`. Without a terminal, gum never runs, and the
cleanup guard still exits 1 unless `--allow-cleanup` is passed.

## Alternatives considered

- **Keep the packaged binary.** A second runner with custom parsing to
  maintain.
- **`just` as the runner.** Another tool and syntax. `just` was installed
  then, unused; [#57](https://github.com/ranokay/dotfiles/issues/57) removed
  it.
- **Per-subcommand shell aliases.** No discovery and guaranteed drift.
- **A Python or Go CLI.** A new runtime for no gain over mise tasks.
- **A zsh function for `mac`.** It was the first shortcut; bash, agents and
  scripts could not call it, every call paid about 0.1 s for
  `mise tasks --json`, and `mac help` was a hand-written copy of the task
  descriptions.
- **Porting `_lib` to Nushell.** Structured records would replace the
  tab-separated ones, at the cost of a second language beside bash. Deferred
  until [#57](https://github.com/ranokay/dotfiles/issues/57) and
  [#58](https://github.com/ranokay/dotfiles/issues/58) landed; `_lib` is still
  719 lines after them, so
  [#72](https://github.com/ranokay/dotfiles/issues/72) measures a port of one
  slice before deciding.

## Consequences

Built ([#5](https://github.com/ranokay/dotfiles/issues/5)): the repository's
`switch` task is gone, so `mac apply` is the only activation path. Built
([#7](https://github.com/ranokay/dotfiles/issues/7)): the subcommands are mise
file tasks in `mise-tasks/mac/`, Home Manager links them to
`~/.config/mise/tasks/mac/`, a zsh function forwards to them, and the packaged
binary and `scripts/mac.sh` are gone. `status`, `diff` and `doctor` keep their
JSON shapes ([docs/json.md](../json.md)). Built
([#62](https://github.com/ranokay/dotfiles/issues/62)): the zsh function and
the hand-written `help` task gave way to the `mac` program, generated help,
the color rule and the three gum uses.

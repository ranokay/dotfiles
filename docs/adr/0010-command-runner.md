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
manual, restore, plus `help`), with arguments declared by `#USAGE` comments.
Home Manager links those files to `~/.config/mise/tasks/mac/`, so
`mise run mac:apply` works in every directory; inside this repository the repo
copy wins. A small zsh function named `mac` forwards its first argument to the
matching task. The packaged binary and `scripts/mac.sh` go away. Exit codes
stay 0 clean, 1 drift, 2 error, and status, diff and doctor keep stable JSON.

## Alternatives considered

- **Keep the packaged binary.** A second runner with custom parsing to
  maintain.
- **`just` as the runner.** Another tool and syntax. `just` was installed
  then, unused; [#57](https://github.com/ranokay/dotfiles/issues/57) removed
  it.
- **Per-subcommand shell aliases.** No discovery and guaranteed drift.
- **A Python or Go CLI.** A new runtime for no gain over mise tasks.

## Consequences

Built ([#5](https://github.com/ranokay/dotfiles/issues/5)): the repository's
`switch` task is gone, so `mac apply` is the only activation path. Built
([#7](https://github.com/ranokay/dotfiles/issues/7)): the subcommands are mise
file tasks in `mise-tasks/mac/`, Home Manager links them to
`~/.config/mise/tasks/mac/`, a zsh function forwards to them, and the packaged
binary and `scripts/mac.sh` are gone. `status`, `diff` and `doctor` keep their
JSON shapes ([docs/json.md](../json.md)). The zsh function is a shortcut, not a
second implementation.

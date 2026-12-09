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
copy wins. A small program named `mac` runs the matching task file and prints
help generated from each task's `#MISE description` and `#USAGE` flags; its zsh completion asks the program for the same lists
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
- **Porting `_lib` to Nushell.** Rejected after a measured port of one slice
  ([#72](https://github.com/ranokay/dotfiles/issues/72)): the Homebrew cleanup
  report, which is `cleanup_sets`, its helpers and the `report_*` readers,
  rewritten in Nushell 0.117 to return one structured record. It matched the
  bash output on all 16 fixture closures of `tests/homebrew-cleanup.sh`
  without changing a fixture input. The 13 assertions on the tab records and
  the 3 helper tests would change shape.
  - Lines: 156 lines of bash code (199 with comments) became 105 of Nushell
    (132) after `nufmt`, a third fewer.
  - Startup per task, by hyperfine over 40 runs: `bash -c :` 7.7 ms,
    `nu -n --no-std-lib` 9.0 ms, `nu -n` 11.7 ms. On the fixtures the slice
    ran faster in Nushell (43 ms against 71 ms) because bash forks sed, awk
    and grep.
  - Lines and startup favour the port; the cost is elsewhere. Nushell is a
    134.1 MiB closure the machine does not otherwise carry. It is pre-1.0 and
    changes syntax between releases: `get -i`, which older releases
    documented, is a parse error in 0.117, so a daily lock update can fail the
    gate until the tasks are rewritten. Its formatter is `nufmt`
    0.1.6-unstable, and nothing lints it the way shellcheck lints bash.
  - The saving also needs whole tasks in Nushell. `diff`, `apply`, `rollback`
    and `doctor` share the slice, and a bash task that reads its JSON still
    needs jq.
  - Revisit when Nushell reaches 1.0, or when it is on the machine for another
    reason.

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
the color rule and the three gum uses. Changed: `mac` runs the task file
itself instead of `mise run`, setting the same `usage_*` variables, because
mise printed "ERROR task failed" under every non-zero exit, drift (1)
included. Every `#USAGE` flag is an on/off switch, so the program needs no
argument parser; a flag the task does not declare exits 2 before it runs.
`mise run mac:<sub>` keeps working.

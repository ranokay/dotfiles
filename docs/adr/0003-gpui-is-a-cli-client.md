# GPUI is a thin client over the mac CLI

Status: Superseded by [ADR 0014](0014-gui-deferred.md)

## Context

This record chose GPUI for a deferred v2 GUI before the CLI contract existed
and without comparing frameworks. The GUI is still unscheduled.

## Decision

Superseded. The GUI is deferred, the framework is undecided, and any future
GUI is a read-only client of `mac … --json` that never writes state.
[ADR 0014](0014-gui-deferred.md) governs.

## Alternatives considered

- **Keep this decision.** Premature: nothing depends on GPUI, and no
  requirements justify the choice.
- **Choose a framework now.** Same mistake with a different name.

## Consequences

No code or configuration depends on GPUI. This file keeps its title and
filename so old links resolve, and the original text is in git history. The
JSON contract is preserved by [#7](https://github.com/ranokay/dotfiles/issues/7)
for whichever client is built later.

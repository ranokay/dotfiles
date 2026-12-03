# The GUI is deferred and read-only

Status: Accepted. Supersedes [ADR 0003](0003-gpui-is-a-cli-client.md)

## Context

A v2 GUI was previously assigned to GPUI before the CLI contract was settled.
The CLI already exposes status, diff and doctor as text and JSON, and a GUI is
not on the critical path.

## Decision

No GUI work now. When one is built, it is a read-only client of
`mac … --json`: it never writes defaults, packages or configuration, and apply
goes through the CLI. The framework is undecided between GPUI and Rune; Rune's
headless, agent-driven mode counts in its favour. Choose it when GUI work
starts, against the JSON contract.

## Alternatives considered

- **Choose GPUI now.** Premature, and nothing depends on it; this is what
  ADR 0003 did.
- **Choose Rune now.** The headless mode is attractive, but the requirements
  are not known yet.
- **Build the GUI as a second source of truth.** Forbidden by
  [ADR 0001](0001-nix-first-ownership.md).
- **Never build a GUI.** Unnecessary closure.

## Consequences

No GUI is built. [#7](https://github.com/ranokay/dotfiles/issues/7) keeps stable JSON for status, diff and doctor, which is
the only interface a future client needs. There is no implementing issue for
the GUI itself because it is deliberately unscheduled.

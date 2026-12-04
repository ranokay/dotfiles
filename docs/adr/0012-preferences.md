# A preference has one mechanism and one file

Status: Accepted

## Context

macOS preferences need two mechanisms: `system.defaults` is typed and
validated but incomplete, while nix-plist-manager reaches untyped keys. Two
mechanisms writing the same key produce last-writer-wins drift that neither
validation nor review catches.

## Decision

A key is written by exactly one of three files:
`modules/darwin/defaults/system.nix` (typed `system.defaults`, including
`CustomSystemPreferences`), `modules/darwin/defaults/plist.nix` (system-level
nix-plist-manager keys), or `modules/home/defaults.nix` (per-user
nix-plist-manager keys). The split is documented here and in `AGENTS.md`
rule 4. Nothing kills animation, changes a security or privacy switch, or
guesses taste. Spotlight exclusions are the one privacy-related system state
outside this rule; [ADR 0017](0017-spotlight-exclusions.md) owns them and each
is an explicit user request, not a guessed default.

## Alternatives considered

- **One large nix-plist-manager file.** Loses typed validation.
- **Imperative `defaults write` scripts.** No validation and no reviewable
  diff.
- **Leave the split unconstrained.** Duplicate keys and silent
  last-writer-wins.

## Consequences

Built: the three files, this record and rule 4 in `AGENTS.md`. Adding a
preference starts by checking all three files. `modules/home/defaults.nix`
has a file-header territory map; `system.nix` has an inline note; `plist.nix`
relies on this record.

Spotlight exclusions are system state, not preference keys;
[ADR 0017](0017-spotlight-exclusions.md) owns them.

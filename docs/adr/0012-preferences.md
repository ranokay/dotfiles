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
nix-plist-manager keys). The split is documented here, in `AGENTS.md` rule 4
and in `modules/darwin/defaults/default.nix`. Nothing kills animation, changes
a security or privacy switch, or guesses taste.

## Alternatives considered

- **One large nix-plist-manager file.** Loses typed validation.
- **Imperative `defaults write` scripts.** No validation and no reviewable
  diff.
- **Leave the split unconstrained.** Duplicate keys and silent
  last-writer-wins.

## Consequences

Built: the three files, this record and rule 4 in `AGENTS.md`. Adding a
preference starts by checking all three files. Only
`modules/home/defaults.nix` currently carries a territory comment; the other
two rely on this record.

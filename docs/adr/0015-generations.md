# Generations: 30 days, minimum 10

Status: Accepted

## Context

Determinate owns store garbage collection, but a generation still counts as
live until its link is deleted, so GC alone cannot bound the system. Nothing
pruned generations, and rollback should stay useful for weeks rather than
days.

## Decision

Keep system and Home Manager generations younger than 30 days and always the
newest 10, then delete older links and run store GC. `mac clean` performs this
with `sudo`; doctor warns above 30 generations.

## Alternatives considered

- **Keep 5 generations.** The old plan's window is too short for a
  month-later rollback.
- **Keep everything.** The store grows without bound.
- **Rely on GC alone.** It cannot remove live generations.
- **Prune during activation.** Unattended deletion on every switch.

## Consequences

Built ([#7](https://github.com/ranokay/dotfiles/issues/7)): `mac clean` prunes
system and Home Manager generations older than 30 days while keeping the newest
10 and never the active generation, then runs `nix store gc`; `--dry-run` prints
the selection. `mac doctor` warns above 30 generations. `--mise`, `--backups`
and `--agents` still remove the pre-Nix leftovers and caches.

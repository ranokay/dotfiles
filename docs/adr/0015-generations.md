# Generations: 30 days, minimum 10

Status: Accepted

## Context

Determinate owns store garbage collection, but a generation still counts as
live until its link is deleted, so GC alone cannot bound the system. Nothing
pruned generations, and rollback should stay useful for weeks rather than
days.

## Decision

Keep generations younger than 30 days and always the newest 10, then delete
older links and run store GC. `mac clean` performs this; doctor warns above 30
system generations.

Home Manager runs inside nix-darwin, so its generations are system
generations; it has no profile of its own to prune.

[nh](https://github.com/nix-community/nh) applies the rule
([#58](https://github.com/ranokay/dotfiles/issues/58)):
`nh clean all --keep 10 --keep-since 30d --keep-one`. It always keeps each
profile's active generation, removes stale GC roots while keeping one per
direnv project, elevates itself for the root-owned profiles, then runs store
GC. The numbers come from the generated expectations, not the task. `--dry-run`
runs `nh clean profile` on the system profile and `nh clean user`, both with
`--dry --no-gc`, because `nh clean all --dry` still asks for sudo.

## Alternatives considered

- **Keep 5 generations.** The old plan's window is too short for a
  month-later rollback.
- **Keep everything.** The store grows without bound.
- **Rely on GC alone.** It cannot remove live generations.
- **Prune during activation.** Unattended deletion on every switch.
- **Keep the task's own selection.** It re-implemented `nh clean` with
  `nix-env --delete-generations`, and its Home Manager branch covered a
  profile that does not exist.

## Consequences

Built ([#7](https://github.com/ranokay/dotfiles/issues/7)): `mac clean` prunes
system and Home Manager generations older than 30 days while keeping the newest
10 and never the active generation, then runs `nix store gc`; `--dry-run` prints
the selection. `mac doctor` warns above 30 generations. `--mise`, `--backups`
and `--agents` still remove the pre-Nix leftovers and caches.

Changed by [#58](https://github.com/ranokay/dotfiles/issues/58): nh does the
selection and the GC, `tests/generations.sh` checks the arguments it receives,
and the Home Manager branches are gone from the tasks and tests.

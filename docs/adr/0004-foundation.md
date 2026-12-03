# nix-darwin, Home Manager and Determinate Nix

Status: Accepted

## Context

One Mac, a 500 GB disk and agentic work as the primary workload need pinned
system and user configuration with generations to roll back to. Determinate
Nix is already installed and owns the daemon, the store, garbage collection
and Nix upgrades.

## Decision

nix-darwin and Home Manager run on `nixpkgs-unstable`; nix-darwin and
Home Manager track `master` and follow the single nixpkgs input. Determinate
Nix owns the daemon, store, GC and upgrades through `determinateNix.enable`,
which turns off nix-darwin's own Nix management; `nix.gc` and `nix.optimise`
are never configured. Inputs move together, except `llm-agents`, which has its
own cadence ([ADR 0005](0005-updates.md)).

## Alternatives considered

- **`mise bootstrap` as system manager.** Reintroduces `latest` everywhere,
  with no generations, closure or rollback.
- **Impermanence.** No darwin support; hand-rolling it on macOS buys nothing.
- **Tack.** A non-standard pinning layer that nix-darwin, Home Manager and
  Renovate do not understand; per-input cadence is covered by CI update PRs.
- **AppStateSaver.** Reintroduces undeclared state ([ADR 0013](0013-app-state.md)).
- **Stable nix-darwin with unstable nixpkgs.** The state version would lie,
  and one host does not justify a stable/unstable matrix.

## Consequences

Built: `flake.nix`, `modules/darwin/nix.nix` and `hosts/mac/`. Unstable
everywhere means updates move as one weekly change. nix-darwin GC and optimise
stay off-limits; Determinate's GC schedule applies, and `mac clean` is the
intended manual lever for generations once [#7](https://github.com/ranokay/dotfiles/issues/7)
lands ([ADR 0015](0015-generations.md)). No overlays
([ADR 0011](0011-build-time.md)).

# Homebrew is a pinned cask runner

Status: Accepted

## Context

nix-homebrew pins brew itself, but `taps` is empty and taps stay mutable, so
cask versions depend on whatever tap state is on disk. `cleanup = "none"`
lets undeclared casks and their data accumulate. Fonts come from casks even
though nixpkgs has them, and App Store apps are only on the manual checklist.

## Decision

Homebrew installs casks only, never formulae. `homebrew-core` and
`homebrew-cask`, plus any tap a declared cask needs, are non-flake inputs
passed to `nix-homebrew.taps` with `mutableTaps = false`, so cask versions
move only when the weekly update PR bumps those inputs. `onActivation.cleanup`
becomes `"zap"` after [#1](https://github.com/ranokay/dotfiles/issues/1)'s
inventory is approved; until then cleanup stays `"none"`, behind a `vars/`
boolean added by [#8](https://github.com/ranokay/dotfiles/issues/8).
`mac diff` compares the declared casks with `brew list --cask` and lists any
that activation would remove or zap. Fonts come from nix-darwin
`fonts.packages`. `masApps` is declared only if nix-darwin can use a nixpkgs
`mas` without adding a Homebrew formula; otherwise App Store apps stay manual.

## Alternatives considered

- **Homebrew formulae.** Rule 2 forbids them and they shadow nixpkgs.
- **Unpinned taps.** Cask versions depend on disk state, not `flake.lock`.
- **`cleanup = "none"`.** Drift accumulates, including app data.
- **Fonts from casks.** Duplicate owners when nixpkgs has the fonts.
- **`mas` from Homebrew.** That is a formula, which rule 2 forbids.

## Consequences

Partly built: casks only, no brew on PATH, and nix-homebrew pinned. Not built:
tap pinning, zap cleanup, Nix fonts, the `masApps` result and cask-removal
reporting — all [#8](https://github.com/ranokay/dotfiles/issues/8), after the inventory in [#1](https://github.com/ranokay/dotfiles/issues/1). Today cleanup is `"none"` and
the four font casks are still declared.

# Homebrew is a pinned cask runner

Status: Accepted

## Context

nix-homebrew pins brew itself, but `taps` was empty and taps stayed mutable,
so cask versions depended on whatever tap state was on disk.
`cleanup = "none"` let undeclared casks and their data accumulate. Fonts came
from casks even though nixpkgs has them, and App Store apps were only on the
manual checklist. A machine that already has Homebrew keeps its taps as
mutable checkouts, which nix-homebrew refuses to replace with read-only links.

## Decision

Homebrew installs casks only, never formulae. `homebrew-core`,
`homebrew-cask` and `codeforreal1/homebrew-tap` (CompressO's cask) are
non-flake inputs, so their revisions are locked exactly like nixpkgs. They are
passed to `nix-homebrew.taps` with `mutableTaps = false`, and `homebrew.taps`
equals `builtins.attrNames nix-homebrew.taps`, the alignment nix-homebrew's
README asks for: "Setting `homebrew.taps` to equal `nix-homebrew.taps`
attribute names reduces configuration mismatches." A third-party tap needs
explicit trust, so the CompressO cask is declared in
`nix-homebrew.trust.casks`. Cask versions then move only when the weekly
update PR bumps those inputs ([ADR 0005](0005-updates.md)).

`onActivation.cleanup` is `"zap"` only when `vars.homebrewZap` is true, and
that boolean stays false until the inventory in
[#1](https://github.com/ranokay/dotfiles/issues/1) is approved. `mac diff`
lists the installed casks the declaration does not contain, which is the set
a zap would remove; `mac doctor` reports declared-but-missing casks, formula
leaves and a mutable Taps directory, so the two never repeat each other. Fonts
come from
nix-darwin `fonts.packages`, and a `font-*` cask fails evaluation. `masApps`
is declared (empty until [#1](https://github.com/ranokay/dotfiles/issues/1)
brings the app list) because nix-darwin puts a nixpkgs `mas` on the activation
PATH and writes only `mas "Name", id:` lines, never a `brew "mas"` formula.

## Alternatives considered

- **Homebrew formulae.** Rule 2 forbids them and they shadow nixpkgs.
- **Unpinned taps.** Cask versions depend on disk state, not `flake.lock`.
- **`cleanup = "none"` forever.** Drift accumulates, including app data.
- **Zap now.** It would remove casks before [#1](https://github.com/ranokay/dotfiles/issues/1)'s
  inventory is approved.
- **Fonts from casks.** Two owners for one family: the cask copies stay in
  `~/Library/Fonts` next to the `/Library/Fonts/Nix Fonts` links.
- **`mas` from Homebrew.** That would be a formula, which rule 2 forbids;
  nix-darwin avoids it by using the nixpkgs `mas` during activation.

## Consequences

Built by [#8](https://github.com/ranokay/dotfiles/issues/8): `flake.lock`
pins the three taps, and nix-homebrew links their store copies as
`$HOMEBREW_LIBRARY/Taps`, so `brew update` and `brew tap` cannot move the
catalog. The other six taps the old machine carried are no longer pinned
(`abue-ammar/tinycast`, `aprilnea/tap`, `barutsrb/tap`, `omacom/mac`,
`periphery-pro/tap`, `withgraphite/tap`); the one installed artefact from
them, `periphery-pro/tap/periphery-cli`, is replaced by the pinned release
binary in [ADR 0016](0016-pinned-release-binaries.md) and removed by the
formula cleanup in [#2](https://github.com/ranokay/dotfiles/issues/2). The four font
casks are gone from `homebrew.casks`; `fonts.packages` provides the same
families. `mac diff` prints `casks to remove` from the
generated expectations versus `brew list --cask`, and `mac doctor` no longer
repeats that list. `mac apply` and `mac update` preflight the Taps directory
and print the move command instead of failing activation halfway; the same
step is in [docs/runbook.md](../runbook.md), and `mac doctor` reports a
mutable Taps directory. `tests/taps.sh` pins the preflight's two outcomes.
The runbook also carries the one-time removal of the font casks that
`cleanup = "none"` leaves installed. Not built: the `zap` cleanup, which waits
for [#1](https://github.com/ranokay/dotfiles/issues/1)'s inventory.

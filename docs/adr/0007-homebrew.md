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
that boolean stays false until the [#1](https://github.com/ranokay/dotfiles/issues/1)
cutover is verified. `mac diff`
lists the installed casks the declaration does not contain, which is the set
a zap would remove; `mac doctor` reports declared-but-missing casks, formula
leaves and a mutable Taps directory, so the two never repeat each other. Fonts
come from
nix-darwin `fonts.packages`, and a `font-*` cask fails evaluation. `masApps`
is declared because nix-darwin puts a nixpkgs `mas` on the activation
PATH and writes only `mas "Name", id:` lines, never a `brew "mas"` formula.

[#1](https://github.com/ranokay/dotfiles/issues/1) landed the rest of the
inventory. Twenty-three apps join `homebrew.casks`, and the stable `t3-code`
cask is dropped because T3 Code (Nightly) is the only copy in use. Each of
those casks was checked against the installed bundle: the `app` artifact name,
the `CFBundleIdentifier`, and the TeamIdentifier against the vendor on the
cask homepage. Five proposal apps stay manual: Ardia, BetterAudio and Droppy
are nightly or beta copies, and Glance's and Fedora Media Writer's pinned
casks (`glance-chamburr`, `fedora-media-writer`) are disabled by the tap
because they fail Gatekeeper. `docs/manual.md` carries every manual app with
its reason.

Adoption is not a reinstall. `brew bundle` passes `--adopt` to the install it
runs (`Library/Homebrew/bundle/installer.rb`), which keeps the existing app
bundle and discards the download. For a cask without
`auto_updates`, Homebrew refuses when the installed and staged bundle versions
differ, and a `pkg` or `installer` artifact ignores adoption and runs the
vendor installer; those casks get one ordered pre-install before `mac apply`
(`docs/runbook.md`). The eight kept App Store apps are declared in
`masApps` by the ID from their receipt.

The pinned taps are the catalog, so evaluation refuses a declared cask that no
tap provides. A token may be bare or tap-qualified (`user/tap/token`), and a
qualified token must come from that tap; `lib/cask-membership.nix` reads the
tap trees and the failed assertion stops `nix flake check` before activation.

## Alternatives considered

- **Homebrew formulae.** Rule 2 forbids them and they shadow nixpkgs.
- **Unpinned taps.** Cask versions depend on disk state, not `flake.lock`.
- **`cleanup = "none"` forever.** Drift accumulates, including app data.
- **Zap before the inventory landed.** It would remove casks with no declared
  replacement.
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
one-time formula cleanup in [docs/runbook.md](../runbook.md). The
four font casks are gone from `homebrew.casks`; `fonts.packages` provides the
same families. `mac diff` prints `casks to remove` from the
generated expectations versus `brew list --cask`, and `mac doctor` no longer
repeats that list. `mac apply` and `mac update` preflight the Taps directory
and print the move command instead of failing activation halfway; the same
step is in [docs/runbook.md](../runbook.md), and `mac doctor` reports a
mutable Taps directory. `tests/taps.sh` pins the preflight's two outcomes.
The runbook also carries the one-time removal of the font casks that
`cleanup = "none"` leaves installed, and the ordered adoption commands for the
[#1](https://github.com/ranokay/dotfiles/issues/1) cutover.

The `zap` cleanup is not enabled yet. Flipping it needs `t3-code` absent from
`brew list --cask` first: the stable cask's `zap` list shares
`com.t3tools.t3code` paths with T3 Code (Nightly), which is the running agent
host. The flip waits for `mac doctor` to exit 0 and `mac diff` to report no
drift and no casks to remove.

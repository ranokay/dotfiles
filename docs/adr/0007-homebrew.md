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

`onActivation.upgrade` is on, so the next `mac apply` after such a bump
moves the installed casks to the pinned versions instead of leaving them at
whatever version first installed them. No cask is greedy: brew upgrades a
cask that updates itself (`auto_updates`) only while its app is older than
the pin, and leaves `:latest` casks alone. The same `brew bundle` step runs
`mas upgrade` for outdated App Store apps, which needs the App Store sign-in
`masApps` already requires. `mac diff` lists the cask upgrades under
`casks to upgrade`, and `mac apply` names them before it activates.

`onActivation.cleanup` is `"zap"` (`vars.homebrewZap`). It was flipped for
[#25](https://github.com/ranokay/dotfiles/issues/25) after the inventory
landed and the zap audit found nothing installed that cleanup would remove.
When the target closure cleans up, `mac diff` lists the removal set as
`casks to zap` or `casks to remove` according to the mode, plus
`formulae to uninstall`, `taps to untap` and `App Store apps to uninstall`.
`mac doctor` looks at the running state instead: declared-but-missing casks
and App Store apps, a count of formula leaves, and a Taps link left on
another generation's store path.
Fonts come from
nix-darwin `fonts.packages`, and a `font-*` cask fails evaluation. `masApps`
is declared because nix-darwin puts a nixpkgs `mas` on the activation
PATH and writes only `mas "Name", id:` lines, never a `brew "mas"` formula.

`mac diff`, `mac apply` and `mac rollback` read the removal set from the
system closure they are about to activate
([#34](https://github.com/ranokay/dotfiles/issues/34)). That closure's
`activate` script names its Brewfile and cleanup flags, and
`brew bundle cleanup --file=<Brewfile>` without `--force` is the dry run. It
lists casks, formulae, taps and App Store apps with the pinned Homebrew and
the closure's `mas` on `PATH`; cask, formula and tap rows are taken from it,
while App Store removals are computed from `mas list` so a missing dry-run
section is never empty. The dry run's own App Store section is ignored
because `mas list` is the authority; any other non-empty section the helper
does not recognise makes the set unknown rather than dropping removals it
cannot name.
`apply` checks the closure it just built before `switch`; `rollback` names the
generation below the current one in `$SYSTEM_PROFILE` before
`darwin-rebuild --rollback`, so it never reads the working tree's
`expected.json`. A non-empty set is printed entry by entry and confirmed on a
TTY; outside a terminal, `apply` and `rollback` exit 1 unless
`--allow-cleanup` is passed. A set the closure cannot answer for (for example no `brew` or `mas`,
a failing `mas list` or dry run, a non-empty cleanup section the helper does
not recognise, or an activate script the helper does not recognise) refuses
with exit 2 unless allowed, and is never read as empty.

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
binary in [ADR 0016](0016-pinned-release-binaries.md) and was removed by a
one-time formula cleanup. The
four font casks are gone from `homebrew.casks`; `fonts.packages` provides the
same families. `mac diff` prints the removal set from the target closure's
Brewfile and brew dry run, and `mac doctor` no longer repeats that list. `mac apply` and `mac update` preflight the Taps directory
and print the move command instead of failing activation halfway, and
`mac doctor` reports a mutable Taps directory. `tests/taps.sh` pins the
preflight's two outcomes. The one-time steps of the
[#1](https://github.com/ranokay/dotfiles/issues/1) cutover (adopting the
installed casks, removing the formula leaves and font casks) ran once; the
runbook keeps only the path from a wiped disk, and git history keeps the
cutover commands.

The `zap` cleanup is on ([#25](https://github.com/ranokay/dotfiles/issues/25)).
All four preconditions held: `t3-code` was absent from `brew list --cask`,
`mac diff` reported no drift and no casks to remove, `mac doctor` exited 0,
and the zap audit on the pinned `homebrew-cask` revision found no declared
cask whose `zap` stanza reaches a manual app's bundle or data. The audit did
find one latent overlap with a manual tool: `warp`'s `zap` list includes
`~/.warp`, which also holds the Warp TUI (`docs/manual.md`). Nothing is
removed while `warp` stays declared; the runbook says to reinstall the TUI if
that cask goes.

Dropping a cask from `homebrew.casks` uninstalls it and deletes every path in
its `zap` stanza at the next `mac apply`, after listing and confirming the
removals. Trying an app therefore means declaring its cask, or removing it
before the next apply. Cleanup also
uninstalls undeclared formulae with `brew uninstall --formula --force` and
untaps undeclared taps; on this machine both sets are empty, because the flake
declares no formulae and the installed taps are the three it pins.

App Store apps follow the same rule while at least one is declared:
Homebrew's `mac_app_store` bundle extension uninstalls every `mas list` app
whose id is not a Brewfile `mas` entry, contrary to nix-darwin's
`homebrew.masApps` option documentation, which still says removed apps are
not uninstalled. With an empty `masApps` the extension returns no cleanup
items and nothing is uninstalled. In the pinned brew (`brew-src` 7.0.15,
the `nix-homebrew` input), `Library/Homebrew/bundle/extensions/mac_app_store.rb:145`
(`cleanup_items`) returns every `mas list` app whose id is not a Brewfile
`mas` entry, and `:158` (`uninstall_package!`) runs `mas uninstall`.
nix-darwin puts that `mas` on the activation PATH, so cleanup runs it.
`mac diff` reports the set as `App Store apps to uninstall`, and `mas list`
on this machine is exactly the eight declared ids.

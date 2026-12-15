# Selected CLIs may come from a pinned upstream release binary

Status: Accepted

## Context

mise releases almost daily: 30 releases between 2026-10-18 and 2026-12-02.
nixpkgs-unstable lags by weeks — the pinned nixpkgs carries 2026.10.17 and the
newest unstable only carries 2026.11.6 — while `ranokay/factory` requires
`min_version = "2026.11.10"`. Every mise command in a Factory repository failed
its version check, including the Factory Run gate and, until the stale shims
were deleted, the secret-guard prompt hook
([ranokay/factory#321](https://github.com/ranokay/factory/issues/321)). Nix
must stay the only owner of the binary ([ADR 0001](0001-nix-first-ownership.md)),
and the fix cannot depend on a self-updater that writes outside the flake.

## Decision

A CLI may take its binary from a pinned upstream release asset when nixpkgs is
too slow to carry the version projects require, or does not carry the product
at all (Periphery Pro is proprietary). Nix still owns the artifact: a
derivation in `packages/` fetches the official asset with a fixed hash,
verified against the release's published checksums, installs the binary and
whatever documentation or shell integration the archive ships, and is exposed
as a flake package (`packages.aarch64-darwin.mise`). Home Manager installs that
output, so only the Nix closure changes. Version and hash move with one command:
`scripts/bump-release.sh <mise|periphery|macbar|thymer|all>` picks the newest
full GitHub release (the newest prerelease when a project publishes only
prereleases) or Thymer's newest electron-updater feed entry, checks the asset
against GitHub's published digest or the feed's sha512 and rebuilds the package
before printing the new version, restoring the old pin on any failure. The
daily update workflow ([#6](https://github.com/ranokay/dotfiles/issues/6),
[#21](https://github.com/ranokay/dotfiles/issues/21)) runs it next to the
`llm-agents` bump; nothing updates on the Mac itself
([ADR 0005](0005-updates.md)).

## Alternatives considered

- **nixpkgs.** Its cadence is too slow: the pinned nixpkgs was weeks behind
  and even the newest unstable could not satisfy the Factory's minimum version.
  The open-source `periphery` in nixpkgs is also a different product from
  Periphery Pro, so no version of nixpkgs would do.
- **mise self-update outside Nix.** No pin and no rollback, and the binary
  changes under the Factory hooks without a commit.
- **Build from source with an override.** Compiles a large Rust tree on every
  update; [ADR 0011](0011-build-time.md) keeps the local build budget for
  configuration derivations only.

## Consequences

Built ([#10](https://github.com/ranokay/dotfiles/issues/10)):
`packages/mise.nix`, the `mise` flake package,
`programs.mise.package` in `modules/home/packages.nix`, and
`scripts/bump-mise.sh`. The binary is pinned by hash like any other source, so
a failed update is a revert; `mise self-update` cannot write into the read-only
store. `nix-update` cannot drive this flake under Determinate Nix's lazy trees
(it evaluates an unrealized source path) and its default feed picks workspace
tags such as `vfox-…`, hence the small script.

Built by [#6](https://github.com/ranokay/dotfiles/issues/6): the daily update
workflow runs `scripts/bump-mise.sh` next to the `llm-agents` bump, so the pin
moves in the same PR. Built by
[#2](https://github.com/ranokay/dotfiles/issues/2): the same owner carries
Periphery Pro, which has no nixpkgs counterpart — `packages/periphery-cli.nix`
plus `scripts/bump-periphery.sh`, which verifies the release asset's published
digest before rewriting the pin. The two bump scripts stay separate because
the release channels (prerelease-only, no `releases/latest`) and checksum
sources (`SHASUMS256.txt` versus an asset digest) differ;
[#21](https://github.com/ranokay/dotfiles/issues/21) runs the Periphery bump
in the same daily workflow. Changed by [#54](https://github.com/ranokay/dotfiles/issues/54): `hk` joined
as `packages/hk.nix`. hk 2.15 serves its Pkl schema from the binary, which
removes the version pin from `hk.pkl`, and nixpkgs still ships 2.14. The two
bump scripts became `scripts/bump-release.sh`: GitHub now publishes a digest
for every release asset, so one verification path and one release-selection
rule (newest full release, else newest prerelease) cover the GitHub
artifacts. Changed by [#84](https://github.com/ranokay/dotfiles/issues/84):
macbar ([ADR 0020](0020-macbar.md)) joined as `packages/macbar.nix`, an app
bundle rather than a CLI. The script runs each artifact by its path in the
package and, for a bundle, also requires `codesign --verify --strict` to pass
before the pin moves. For macbar, a release we build, the asset must also
carry a build provenance attestation signed by its `release.yml` on a
GitHub-hosted runner (`gh attestation verify`). Changed by
[#112](https://github.com/ranokay/dotfiles/pull/112): `hk` left the pinned set
once nixpkgs caught up to 2.16, so `hk` comes from nixpkgs again and
`packages/hk.nix` and the `hk` bump target are gone.

Changed by [#121](https://github.com/ranokay/dotfiles/pull/121): Thymer
joined as `packages/thymer.nix`, an app bundle with no Homebrew cask
that publishes through an electron-updater feed rather than GitHub releases.
Its bump target reads `latest-mac.yml` for the zip's version and sha512,
checks the downloaded zip against that sha512, and checks the unpacked
bundle's `CFBundleShortVersionString` and Developer ID team (`R55N9K25P6`)
before moving the pin. Home Manager's `targets.darwin.copyApps` copies the
bundle to `~/Applications/Home Manager Apps` for Spotlight; that copy is
writable and Thymer's updater has no official off switch, so the next
`mac apply` restores the pinned bundle.

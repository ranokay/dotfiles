# Upstream workarounds

Each entry is code that exists only because an upstream project behaves a
certain way. The code comment cites the ID; the `workarounds` flake check fails
when a cited ID is missing here or an ID here is cited nowhere. The upstream
links point at the revision `flake.lock` pins today. When an update makes a
removal condition true, delete the code and the entry in the same change.

## WA-001: homebrew-core stays a tap

- **Upstream:** nix-homebrew exports `HOMEBREW_NO_INSTALL_FROM_API` only when
  `homebrew/homebrew-core` is one of its taps
  ([`modules/default.nix`](https://github.com/zhaofengli/nix-homebrew/blob/b279e781fbfede43b2b20e7278cf3c5312ca3301/modules/default.nix#L129-L131)).
  Without it, `brew` installs casks from the live API instead of the pinned
  homebrew-cask.
- **Here:** `homebrew/homebrew-core` stays pinned in the flake and declared in
  `nix-homebrew.taps`, although no formula comes from it; an assertion in
  `modules/darwin/homebrew.nix` keeps it there.
- **Remove when:** nix-homebrew turns off API installs without the core tap.
  Then drop the tap, its flake input and the assertion.

## WA-002: no darwin-uninstaller

- **Upstream:** nix-darwin's uninstaller embeds a second nix-darwin system
  evaluated without this configuration, so it builds the full manual even with
  `documentation.enable = false`
  ([`pkgs/darwin-uninstaller/default.nix`](https://github.com/nix-darwin/nix-darwin/blob/1722c669c27ac41528d73e4933f4bbede026f34b/pkgs/darwin-uninstaller/default.nix#L4-L13)).
- **Here:** `system.tools.darwin-uninstaller.enable = false` in
  `modules/darwin/closure.nix`. Removal is a wipe and restore
  ([runbook](runbook.md)).
- **Remove when:** the embedded system no longer builds the manual, or the
  uninstaller is worth its build time again.

## WA-003: no implicit ssh defaults

- **Upstream:** Home Manager's `programs.ssh.enableDefaultConfig` writes a
  `Host *` block of defaults that it has deprecated, and it warns while the
  option is on
  ([`modules/programs/ssh.nix`](https://github.com/nix-community/home-manager/blob/782454e2b534532bf0dfbd23227cd9c98a7a7f28/modules/programs/ssh.nix#L881-L889)).
- **Here:** `enableDefaultConfig = false` in `modules/home/ssh.nix`, with the
  defaults worth keeping written out in its `"*"` block.
- **Remove when:** Home Manager removes the option or its default becomes
  `false`. Then delete the line.

## WA-004: the Taps link target is read from activation text

- **Upstream:** nix-homebrew builds the taps environment inside its
  `setup-homebrew` activation script and exposes no option for its store path
  ([`modules/default.nix`](https://github.com/zhaofengli/nix-homebrew/blob/b279e781fbfede43b2b20e7278cf3c5312ca3301/modules/default.nix#L603-L606)).
- **Here:** `modules/home/mac/default.nix` finds that script's store path in
  `system.activationScripts.setup-homebrew.text`, and evaluation fails unless
  exactly one line matches. `mac doctor` reads the Taps link target from it.
- **Remove when:** nix-homebrew exposes the taps environment, or the setup
  script, as an option.

## WA-005: hk is a pinned release

- **Upstream:** nixpkgs ships hk 2.14
  ([`pkgs/by-name/hk/hk/package.nix`](https://github.com/NixOS/nixpkgs/blob/f68407657ad294471eb4b2e65d193df26edf729f/pkgs/by-name/hk/hk/package.nix#L23)).
  `hk.pkl` amends `hk:/Config.pkl`, the schema hk 2.15 serves from the binary.
- **Here:** `packages/hk.nix` installs the official 2.15 release asset, and
  the daily update moves it ([ADR 0016](adr/0016-pinned-release-binaries.md)).
- **Remove when:** nixpkgs ships hk 2.15 or newer. Then decide by ADR 0016
  whether hk returns to nixpkgs.

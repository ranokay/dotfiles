# Workarounds

Every place where this configuration does something other than the official
way: a project's own option, package or documented command. Nothing else may
replace an official way, except where a requirement of this machine rules
that way out. The code comment cites the entry's ID. The `workarounds`
flake check fails when a cited ID is missing here, an ID here is cited
nowhere, or an entry lacks a field below. The upstream links point at the
revision `flake.lock` pins today.

Each entry says:

- **Kind:** `defect` (upstream does the wrong thing for this machine), `gap`
  (upstream has no option for it, so the vendor's own tool does it), or
  `requirement` (an official way exists, and a requirement here rules it
  out).
- **Check:** how a removed reason is noticed. `canary` is an entry in
  `checks/workaround-canaries.nix`. It fails the `workaround-canaries` check,
  and so the update PR, once the upstream reason is gone. `check <name>` is a
  flake check of its own. `review` means only a person can tell, by reading
  upstream again.
- **Reviewed:** the last date someone confirmed the reason still holds and no
  official way replaces it.

When a reason goes away, delete the code and the entry in the same change.

## WA-001: homebrew-core stays a tap

- **Kind:** defect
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
- **Check:** canary
- **Reviewed:** 2026-12-15

## WA-002: no darwin-uninstaller

- **Kind:** defect
- **Upstream:** nix-darwin's uninstaller embeds a second nix-darwin system
  evaluated without this configuration, so it builds the full manual even with
  `documentation.enable = false`
  ([`pkgs/darwin-uninstaller/default.nix`](https://github.com/nix-darwin/nix-darwin/blob/47d60cdb05938286ffaa99a5a8bdb88fff23b983/pkgs/darwin-uninstaller/default.nix#L4-L13)).
- **Here:** `system.tools.darwin-uninstaller.enable = false` in
  `modules/darwin/closure.nix`. Removal is a wipe and restore
  ([runbook](runbook.md)).
- **Remove when:** the embedded system no longer builds the manual, or the
  uninstaller is worth its build time again.
- **Check:** canary
- **Reviewed:** 2026-12-15

## WA-003: no implicit ssh defaults

- **Kind:** defect
- **Upstream:** Home Manager's `programs.ssh.enableDefaultConfig` writes a
  `Host *` block of defaults that it has deprecated, and it warns while the
  option is on
  ([`modules/programs/ssh.nix`](https://github.com/nix-community/home-manager/blob/8eb1f6c4d3ab977a0d154dd4f057cdebefaacc1e/modules/programs/ssh.nix#L761-L767)).
- **Here:** `enableDefaultConfig = false` in `modules/home/ssh.nix`, with the
  defaults worth keeping written out in its `"*"` block.
- **Remove when:** Home Manager removes the option or its default becomes
  `false`. Then delete the line.
- **Check:** canary
- **Reviewed:** 2026-12-15

## WA-004: the Taps link target is read from activation text

- **Kind:** gap
- **Upstream:** nix-homebrew builds the taps environment inside its
  `setup-homebrew` activation script and exposes no option for its store path
  ([`modules/default.nix`](https://github.com/zhaofengli/nix-homebrew/blob/b279e781fbfede43b2b20e7278cf3c5312ca3301/modules/default.nix#L603-L606)).
- **Here:** `modules/home/mac/default.nix` finds that script's store path in
  `system.activationScripts.setup-homebrew.text`, and evaluation fails unless
  exactly one line matches. `mac doctor` reads the Taps link target from it.
- **Remove when:** nix-homebrew exposes the taps environment, or the setup
  script, as an option. The canary fails on any new nix-homebrew option, so
  each one is read.
- **Check:** canary
- **Reviewed:** 2026-12-15

## WA-005: hk is a pinned release

- **Kind:** defect
- **Upstream:** nixpkgs ships hk 2.14
  ([`pkgs/by-name/hk/hk/package.nix`](https://github.com/NixOS/nixpkgs/blob/f68407657ad294471eb4b2e65d193df26edf729f/pkgs/by-name/hk/hk/package.nix#L23)).
  `hk.pkl` amends `hk:/Config.pkl`, the schema hk 2.15 and later serve from
  the binary.
- **Here:** `packages/hk.nix` installs the official release asset, and the
  daily update moves it ([ADR 0016](adr/0016-pinned-release-binaries.md)).
- **Remove when:** nixpkgs ships hk 2.15 or newer. Then decide by ADR 0016
  whether hk returns to nixpkgs.
- **Check:** canary
- **Reviewed:** 2026-12-15

## WA-006: Spotlight's privacy list is edited in its volume file

- **Kind:** gap
- **Upstream:** macOS excludes a folder from Spotlight only through System
  Settings > Spotlight > Search Privacy
  ([Apple's guide](https://support.apple.com/guide/mac-help/prevent-spotlight-searches-specific-folders-mchl1bb43b84/mac)).
  `mdutil` works on whole volumes, so no command or configuration profile
  adds a folder.
- **Here:** `modules/darwin/spotlight/spotlight.sh` adds `~/Developer` to the
  Exclusions array of the data volume's `VolumeConfiguration.plist`, the list
  that pane edits, and restarts mds
  ([ADR 0017](adr/0017-spotlight-exclusions.md)).
- **Remove when:** macOS gains a command or a profile key for the privacy
  list. Then use it, or nix-darwin's option if one wraps it.
- **Check:** review
- **Reviewed:** 2026-12-15

## WA-007: power settings per power source

- **Kind:** gap
- **Upstream:** nix-darwin's `power.sleep` options set one value for every
  power source through `systemsetup`
  ([`modules/power/sleep.nix`](https://github.com/nix-darwin/nix-darwin/blob/47d60cdb05938286ffaa99a5a8bdb88fff23b983/modules/power/sleep.nix#L13-L76)).
- **Here:** `modules/darwin/power.nix` runs Apple's `pmset -b` and `pmset -c`
  with `vars.power` at the end of activation, so battery and adapter differ.
- **Remove when:** nix-darwin sets pmset values per power source. The canary
  fails on any new nix-darwin power option, so each one is read.
- **Check:** canary
- **Reviewed:** 2026-12-15

## WA-008: Xcode is selected and launched in activation

- **Kind:** gap
- **Upstream:** nix-darwin has no option for Xcode; Apple's `xcode-select -s`
  picks the developer directory, and `xcodebuild -runFirstLaunch` installs
  the system components and accepts the license (`man xcodebuild`).
- **Here:** `modules/darwin/xcode.nix` runs both at the end of activation,
  only when the hand-installed Xcode at `vars.xcode` needs them.
- **Remove when:** nix-darwin gains an Xcode option.
- **Check:** review
- **Reviewed:** 2026-12-15

## WA-009: hk's global hooks are written by Home Manager

- **Kind:** requirement
- **Upstream:** `hk install --global --mise` writes the `hook.hk-*` entries
  into the global git config
  ([`src/cli/install.rs`](https://github.com/jdx/hk/blob/v2.16.0/src/cli/install.rs#L9-L20)).
  Home Manager owns that file read-only, so hk cannot write it
  ([ADR 0009](adr/0009-hooks.md)).
- **Here:** `modules/home/git.nix` declares the entries hk would write, with
  one change: the profile's `hk`, not `mise x hk`, so a repository without
  an hk pin does not make mise a second owner.
- **Remove when:** the global git config stops being a Home Manager file.
  The `hk-hooks` check fails when hk's own output changes, so the copy
  cannot drift.
- **Check:** check hk-hooks
- **Reviewed:** 2026-12-15

## WA-010: commits are signed without op-ssh-sign

- **Kind:** requirement
- **Upstream:** 1Password signs commits with `op-ssh-sign`, which asks the
  desktop app
  ([1Password's guide](https://developer.1password.com/docs/ssh/git-commit-signing/)),
  so every commit after 1Password locks waits for Touch ID.
- **Here:** `modules/home/signing/` keeps the key in a dedicated ssh-agent,
  loaded through a service account, because agents commit while nobody is at
  the Mac ([ADR 0019](adr/0019-signing-and-ssh.md)).
- **Remove when:** 1Password signs with a service account, or without the
  desktop app.
- **Check:** review
- **Reviewed:** 2026-12-15

## WA-011: mise is a pinned release

- **Kind:** requirement
- **Upstream:** nixpkgs ships mise 2026.11.6
  ([`pkgs/by-name/mi/mise/package.nix`](https://github.com/NixOS/nixpkgs/blob/f68407657ad294471eb4b2e65d193df26edf729f/pkgs/by-name/mi/mise/package.nix#L30)),
  weeks behind mise's daily releases.
- **Here:** `packages/mise.nix` installs the official release asset, and the
  daily update moves it ([ADR 0016](adr/0016-pinned-release-binaries.md)).
- **Remove when:** nixpkgs follows mise's releases within days, or a mise
  release a few weeks old is good enough here.
- **Check:** review
- **Reviewed:** 2026-12-15

## WA-012: VS Code's `code` is a launcher in the profile

- **Kind:** requirement
- **Upstream:** the Visual Studio Code cask links `code` into Homebrew's bin
  directory. The CLI itself lives in the app bundle
  ([VS Code's macOS setup](https://code.visualstudio.com/docs/setup/mac#_launch-vs-code-from-the-command-line)).
- **Here:** Homebrew's bin directory stays off PATH (AGENTS.md rule 2), so
  `modules/home/packages.nix` adds a `code` that runs the app's own CLI.
- **Remove when:** VS Code ships its CLI outside the app bundle, in a place
  that rule 2 allows on PATH.
- **Check:** review
- **Reviewed:** 2026-12-15

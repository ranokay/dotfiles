# Manual checklist

Everything here is outside Nix's reach, either because macOS guards it (TCC,
accounts) or because it needs a human decision (licences, sign-ins).
`mac doctor` checks the parts it can. The exceptions are "Pinned and
proprietary tools" (Nix-owned, listed for provenance) and "Spotlight
exclusions" (enforced by activation; the section carries the TCC fallback).

## System

- [ ] FileVault on, recovery key stored in 1Password.
- [ ] Touch ID enrolled for unlock and `sudo`.
- [ ] System Settings → General → Login Items & Extensions: approve the Nix
      daemons and any Homebrew background item.
- [ ] Firewall on (declared), stealth mode on (declared).
- [ ] iCloud signed in, Desktop & Documents sync **off**.

`com.apple.keyboard.fnState` is read at login, so log out and back in after a
change. `EnableStandardClickToShowDesktop` is read by WindowManager at login,
or after `killall WindowManager`. nix-darwin's activation does not run
`activateSettings -u`; nix-plist-manager runs it only for keyboard shortcuts,
so this repo does not rely on it.

## Privacy and security

- [ ] Full Disk Access: terminal, editor, agent CLI binaries as needed.
- [ ] Screen Recording: only the tools that genuinely need it.
- [ ] Accessibility: only what needs it.
- [ ] No security feature disabled to make a tool work.

## Spotlight exclusions

Activation turns indexing off for `/nix` when Spotlight manages that volume,
excludes `~/Developer` through Spotlight's privacy list, then records the
measured result in the status file declared by `vars.spotlightStatus` for
`mac doctor`. A path that does not exist is recorded `not-present` and never
created. Activation never changes or weakens TCC itself
([AGENTS.md](../AGENTS.md) rule 5).

- [ ] After a major macOS upgrade, re-run
      [ADR 0017](adr/0017-spotlight-exclusions.md)'s probe: one fresh unique
      file in `~/Downloads`, one in `~/Developer`, then
      `mdfind -name <token>` returns the first within seconds and never the
      second.

If the privacy-list read or write is denied:

- [ ] Either grant the terminal that runs `mac apply` Full Disk Access, then
      `mac apply` again;
- [ ] or add `~/Developer` in System Settings → Spotlight → Search Privacy,
      then `mac apply` again so activation can confirm membership.

## Applications

- [ ] App Store signed in before activation; `homebrew.masApps` declares the
      eight kept App Store apps (`docs/runbook.md`).
- [ ] Licences activated (1Password, any paid editor, Periphery Pro).
- [ ] VS Code signed in so Settings Sync restores extensions.
- [ ] T3 Code (Nightly) signed in; it stays manual (see below).
- [ ] macbar's notifications allowed, once: click Allow when macOS asks at its
      first start, or turn on System Settings → Notifications → Macbar. Its
      Settings window controls which transitions notify
      ([ADR 0022](adr/0022-macbar-preferences.md)), and the grant survives an
      update to a new release ([ADR 0020](adr/0020-macbar.md)).
- [ ] 1Password CLI integration enabled (`op signin` works).
- [ ] Signing token in the login Keychain; `mac doctor`'s `signing` row is ok
      (`docs/runbook.md`, Commit signing).

### Application exceptions

Every hand-installed app outside Homebrew and the App Store is listed, with
why it stays manual, in
[`modules/home/mac/manual-apps.nix`](../modules/home/mac/manual-apps.nix):
no cask exists, the cask is pinned to a different build or disabled, or the
app installs itself. On a new machine, install each by hand. `mac inventory`
and macbar's Map show the list, and `mac doctor`'s `apps` row warns on an app
in `/Applications` or `~/Applications` that no cask, App Store receipt, Apple
or the list accounts for, and on a listed app that is not installed. Nix app
bundles sit one level down, in `~/Applications/Home Manager Apps`, which the
row does not read.

Xcode is Apple's and installed by hand from Apple's developer download; it
has no App Store receipt, so `mas list` does not see it and `masApps` cleanup
cannot remove it. `mac apply` then selects it and installs its system
components (`vars.xcode`); simulator platforms stay manual.

## Agents

- [ ] `claude` authenticated.
- [ ] `codex` authenticated.
- [ ] `opencode` authenticated and pointed at the right provider.
- [ ] MCP servers respond (`claude mcp list`, `codex mcp list`).
- [ ] Factory service-account token is stored in Keychain by Factory
      bootstrap; no token file or global environment variable exists.

## Pinned and proprietary tools

- Periphery Pro (`periphery`) is the pinned release binary in
  [`packages/periphery-cli.nix`](../packages/periphery-cli.nix)
  ([ADR 0016](adr/0016-pinned-release-binaries.md)); nixpkgs' `periphery` is
  the open-source edition, not this product.
- macbar (`Macbar.app`) is ranokay's own release, pinned in
  [`packages/macbar.nix`](../packages/macbar.nix) and run from the store by a
  launchd agent; it is in no Applications folder
  ([ADR 0020](adr/0020-macbar.md)).
- Thymer (`Thymer.app`) has no cask, so
  [`packages/thymer.nix`](../packages/thymer.nix) pins its electron-updater
  feed. Home Manager's `targets.darwin.copyApps` copies it to
  `~/Applications/Home Manager Apps` for Spotlight; its updater can replace
  that writable copy, and the next `mac apply` restores the pin.
- `rtk` comes from the `llm-agents` input beside the agent CLIs, so the Claude
  Code PreToolUse hook `rtk hook claude` needs no formula.

## Manual tool exceptions

These remain outside Nix until a deterministic Darwin package exists. Only
`~/.local/bin` and `~/.kiri/bin` are appended after the Nix profile, so a tool
installed elsewhere needs an explicit path; `mac doctor` reports loose
binaries. The names it tolerates are data in
[`modules/home/mac/manual-binaries.nix`](../modules/home/mac/manual-binaries.nix).

- Ardia CLI, Cua, and the CuaDriver CLI link: the `cuadriver` cask owns the
  app, while `~/.local/bin/cua-driver` is the link Cua's installer left.
- Warp TUI: a separate binary under `~/.warp/tui`, not the `warp` cask's app.
  The cask's `zap` list covers `~/.warp`, so removing that cask deletes the
  TUI too; reinstall it afterward.
- Serena, Lume and droppykit.
- `N_m3u8DL-RE` and Poetry in `~/.local/bin`; the Bun-global Codacy/OCR/Oxc
  tools are no longer on PATH.
- Kiri (Docker runtime). It has no cask and writes a PATH line to
  `~/.bash_profile` on install, which `mac doctor` reports until the file is
  moved aside; Home Manager already adds `~/.kiri/bin`.

## Launchd exceptions

Application installers, the Factory and the tools above own the non-Apple
launchd jobs that the flake cannot declare. Their labels and reasons are data
in [`modules/home/mac/launchd-exceptions.nix`](../modules/home/mac/launchd-exceptions.nix);
`mac doctor` reports a plist job that is in neither that file nor the flake.

## Accounts

- [ ] `gh auth status` shows the right account over HTTPS.
- [ ] SSH key present and added to GitHub.
- [ ] Git identity matches (`git config --global user.email`).

## After a restore

- [ ] `mac doctor` clean apart from this list.
- [ ] `mac diff` reports no drift.
- [ ] Reboot, then `mac doctor` again: the Nix daemon must still be running.

# Manual checklist

Everything here is outside Nix's reach, either because macOS guards it (TCC,
accounts) or because it needs a human decision (licences, sign-ins).
`mac doctor` checks the parts it can. The one exception is "Pinned and
proprietary tools" below: those are Nix-owned, listed for provenance.

## System

- [ ] FileVault on, recovery key stored in 1Password.
- [ ] Touch ID enrolled for unlock and `sudo`.
- [ ] System Settings → General → Login Items & Extensions: approve the Nix
      daemons and any Homebrew background item.
- [ ] Firewall on (declared), stealth mode on (declared).
- [ ] iCloud signed in, Desktop & Documents sync **off**.

## Privacy and security

- [ ] Full Disk Access: terminal, editor, agent CLI binaries as needed.
- [ ] Screen Recording: only the tools that genuinely need it.
- [ ] Accessibility: only what needs it.
- [ ] No security feature disabled to make a tool work.

## Applications

- [ ] App Store signed in before activation if `homebrew.masApps` is not
      empty; the app list lands with
      [#1](https://github.com/ranokay/dotfiles/issues/1) (see `docs/runbook.md`).
- [ ] Licences activated (1Password, any paid editor, Periphery Pro).
- [ ] VS Code signed in so Settings Sync restores extensions.
- [ ] T3 Code Nightly signed in; it remains a manual exception because the
      current cask installs Alpha.
- [ ] 1Password CLI integration enabled (`op signin` works).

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
- `rtk` comes from the `llm-agents` input beside the agent CLIs, so the Claude
  Code PreToolUse hook `rtk hook claude` needs no formula.

## Manual tool exceptions

These remain outside Nix until a deterministic Darwin package exists. Only
`~/.local/bin` and `~/.kiri/bin` are appended after the Nix profile, so a tool
installed elsewhere needs an explicit path; `mac doctor` reports loose
binaries. The names it tolerates are data in
[`modules/home/manual-binaries.nix`](../modules/home/manual-binaries.nix).

- Ardia CLI, Cua and CuaDriver.
- Warp TUI, Serena, Lume, Threadbear's runner launcher and droppykit.
- `N_m3u8DL-RE` and Poetry in `~/.local/bin`; the Bun-global Codacy/OCR/Oxc
  tools are no longer on PATH.
- Kiri (Docker runtime). It has no cask and writes a PATH line to
  `~/.bash_profile` on install, which `mac doctor` reports until the file is
  moved aside; Home Manager already adds `~/.kiri/bin`.

## Launchd exceptions

Application installers, the Factory and the tools above own the non-Apple
launchd jobs that the flake cannot declare. Their labels and reasons are data
in [`modules/home/launchd-exceptions.nix`](../modules/home/launchd-exceptions.nix);
`mac doctor` reports a plist job that is in neither that file nor the flake.

## Accounts

- [ ] `gh auth status` shows the right account over HTTPS.
- [ ] SSH key present and added to GitHub.
- [ ] Git identity matches (`git config --global user.email`).

## After a restore

- [ ] `mac doctor` clean apart from this list.
- [ ] `mac diff` reports no drift.
- [ ] Reboot, then `mac doctor` again: the Nix daemon must still be running.

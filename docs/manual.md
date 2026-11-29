# Manual checklist

Everything here is outside Nix's reach, either because macOS guards it (TCC,
accounts) or because it needs a human decision (licences, sign-ins).
`mac doctor` checks the parts it can.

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

- [ ] App Store apps installed and signed in.
- [ ] Licences activated (1Password, any paid editor).
- [ ] VS Code signed in so Settings Sync restores extensions.
- [ ] T3 Code signed in.
- [ ] 1Password CLI integration enabled (`op signin` works).

## Agents

- [ ] `claude` authenticated.
- [ ] `codex` authenticated.
- [ ] `opencode` authenticated and pointed at the right provider.
- [ ] MCP servers respond (`claude mcp list`, `codex mcp list`).
- [ ] Factory service-account token at `~/.config/factory/token`, mode `0600`.

## Accounts

- [ ] `gh auth status` shows the right account over HTTPS.
- [ ] SSH key present and added to GitHub.
- [ ] Git identity matches (`git config --global user.email`).

## After a restore

- [ ] `mac doctor` clean apart from this list.
- [ ] `mac diff` reports no drift.
- [ ] Reboot, then `mac doctor` again: the Nix daemon must still be running.

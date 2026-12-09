# Commits are signed through a 1Password service account

Status: Accepted

## Context

The commit signing key was `~/.ssh/id_ed25519_signing`, an unencrypted file:
any process running as the user could read it, and every backup copied it.
1Password's own signer, `op-ssh-sign`, keeps the key in the vault, but it asks
the desktop app, so every commit after 1Password locks waits for Touch ID.
Agents commit while nobody is at the Mac, and a commit that waits for a finger
never finishes.

`~/.ssh/config` was hand-written. It included `~/.orbstack/ssh/config`, which
no longer existed, kept a `Match all` only for that include, and sat next to
four `config.backup-*` copies. It also names homelab hosts that this public
repository must not.

## Decision

Signing never asks the desktop app:

- The key lives only in the 1Password vault `Signing`, item `Mac signing`. The
  service account `mac-signing` has read access to that vault and nothing
  else.
- Its token is the login Keychain item `mac.signing.op-token`, which
  `/usr/bin/security` reads without a prompt while the user is logged in.
- A Home Manager launchd agent runs a dedicated `ssh-agent` on
  `~/.ssh/agent/signing.sock`.
- `gpg.ssh.program` is the Nix-built `git-ssh-sign`. When that agent lacks the
  key, it reads the token (an exported `OP_SERVICE_ACCOUNT_TOKEN` first, then
  the Keychain) and pipes `op read` into `ssh-add -`. Then it runs
  `ssh-keygen` against that agent. Without a token it fails at once and never
  calls `op`, so it cannot fall back to the desktop app. When no agent answers
  at all, a private agent serves the one signature and stops with it. Only
  `-Y sign` loads the key; verification (`git log --show-signature`) goes
  straight to `ssh-keygen`.
- `user.signingkey` is the literal public key from `vars.signing`, so git
  passes `-U` and the agent signs. Home Manager writes
  `~/.ssh/allowed_signers` from the same key.
- `mac doctor` reports whether the agent holds the key's fingerprint and
  whether the Keychain item exists.

SSH authentication stays on the 1Password agent: Touch ID once per app until
1Password locks. Home Manager's `programs.ssh` owns `~/.ssh/config`. It holds
`Include ~/.ssh/config.d/*` for hosts this repository must not name, a
`github.com` block through the 1Password agent socket, and the defaults kept
from the old implicit block. Factory's bootstrap reads a `github.com` block
through that socket as already set up and leaves the file alone.

The `github.com` block trusts only GitHub's published host keys, pinned in a
store file with `StrictHostKeyChecking yes`, so a changed key fails instead of
prompting. It also multiplexes: one master connection serves every `git`
command for ten minutes after the last one.

## Alternatives considered

- **`op-ssh-sign`.** The key stays in 1Password, but every commit after
  1Password locks waits for Touch ID.
- **The 1Password agent as the signing agent.** The same prompt, reached
  through `SSH_AUTH_SOCK`.
- **A passphrase-protected key file with Apple's Keychain options.** The key
  is still a file every backup copies, and nixpkgs' OpenSSH has no
  `--apple-use-keychain`, so signing would depend on `/usr/bin/ssh-add`.
- **The token in a file or the global environment.** The runbook already
  rules out both for Factory's token: the file would sit in every backup, and
  every process would inherit the variable.
- **Loading the key at login.** It needs the network at login and a second
  path for an agent restart; loading at the first signature covers both.
- **A `github.com` block in `~/.ssh/config.d/`, written by Factory.** The block
  names nothing private, so it belongs with the rest of the declared file.

## Consequences

Built ([#60](https://github.com/ranokay/dotfiles/issues/60)).

- Any process running as the user can still read the token through
  `/usr/bin/security`, and can sign through the agent socket while it holds
  the key. That is what lets signing run unattended. The token reads one
  vault that holds one key, and the key never touches disk.
- The first signature after login or an agent restart needs the network to
  reach 1Password; later ones do not.
- A locked login Keychain or a missing item makes signing fail with a message
  naming the item. Rotating the token or the key is in
  [docs/runbook.md](../runbook.md).
- `~/.ssh/config` is a read-only link into the store. Hand-edited hosts go in
  `~/.ssh/config.d/`; an installer that wants to edit `~/.ssh/config` fails
  and gets reported.
- When GitHub rotates a host key, `git` over SSH fails with a host key
  mismatch until `modules/home/ssh.nix` takes the new keys from
  `gh api meta --jq .ssh_keys`; HTTPS and `gh` are unaffected.
- While a GitHub master connection lives, any process running as the user
  can push through its socket in `~/.ssh` without 1Password asking again.
  This is the same trust the signing agent's socket already gives, for at
  most ten idle minutes.

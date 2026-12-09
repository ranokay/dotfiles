# Restoring a wiped Mac

Two backups exist: this repository (configuration) and Mega (data). Nothing
else is expected to survive.

## 1. Before the wipe

- Confirm `git -C ~/dotfiles status` is clean and pushed.
- Confirm Mega has finished syncing.
- Note the manual state in 1Password: App Store apps, licences, TCC grants.

## 2. Base system

1. Reinstall macOS, create the admin user `ranokay`, enable FileVault.
2. Install Xcode Command Line Tools: `xcode-select --install`.
3. Install Determinate Nix:

   ```sh
   curl -fsSL https://install.determinate.systems/nix | sh -s -- install
   ```

4. Open a new shell and check `nix --version`.
5. Sign in to the App Store (System Settings → Apple Account, then the App
   Store) before the first switch. nix-darwin installs `homebrew.masApps`
   through `mas` from the nixpkgs path it adds for activation, so no Homebrew
   formula is involved.

## 3. Configuration

### First switch

```sh
git clone https://github.com/ranokay/dotfiles.git ~/dotfiles
cd ~/dotfiles
sudo nix run .#darwin-rebuild -- switch --flake .#mac
```

Activation runs as root, so the first switch needs `sudo`; afterwards
`mac apply` asks for it itself. The first switch installs Home Manager,
Homebrew, the shell, the `mac` tasks, and every package, cask and App Store
app declared by the flake. Licences and manual exceptions remain on the
checklist.

### Removing an app

Cleanup removes what the flake does not declare
([ADR 0007](adr/0007-homebrew.md)). To remove an app, delete its cask from
`homebrew.casks`, run `mac diff` to see it under `casks to zap`, then
`mac apply`. A cask installed by hand with `brew install --cask` is removed the
same way, so to try an app, declare its cask.

App Store apps follow the same rule while `homebrew.masApps` is non-empty: an
App Store app whose id is not in it is uninstalled at the next apply, and
`mac diff` lists it under `App Store apps to uninstall`. With an empty
`masApps`, Homebrew skips App Store cleanup. To try an App Store app, declare
it or remove it before the next apply.

The `warp` cask's `zap` list includes `~/.warp`, which also holds the manual
Warp TUI (`docs/manual.md`). Removing that cask deletes the TUI; reinstall it
afterward.

## 4. Credentials

1. Install 1Password, sign in, enable the CLI integration.
2. Restore the SSH key from 1Password, or create a new one and add it to
   GitHub.
3. `gh auth login` — HTTPS, so agents and unattended pushes work.
4. Let Factory bootstrap store its service-account token in Keychain. Do not
   create a token file or export the token into the global environment.
5. Store the signing token in the login Keychain (see Commit signing).
6. Store the Context7 API key, from context7.com's dashboard or 1Password,
   where the shared MCP server reads it at launch
   (`modules/home/agents/mcp.nix`). `pbpaste` keeps it out of shell history:

   ```sh
   (umask 077 && mkdir -p ~/.config/mcp && pbpaste > ~/.config/mcp/context7.key)
   ```

   `mac doctor`'s `agents` row warns while the file is missing or readable
   by others.

### Commit signing

Commits are signed with the key in the 1Password vault `Signing`, item
`Mac signing`, through the read-only service account `mac-signing`
([ADR 0019](adr/0019-signing-and-ssh.md)). `vars.signing` names the public
key, the vault and item IDs, and the Keychain item. Store the service account
token; `security` prompts for it, so it never reaches shell history:

```sh
security add-generic-password -U -a "$USER" -s mac.signing.op-token -w
```

1Password shows a token only once, when it is created. Without a saved copy,
create a new one under 1Password.com → Developer → Service Accounts →
`mac-signing`, then run the command above again. After `mac apply`,
`mac doctor`'s `signing` row reports the agent and the Keychain item, and
`git commit --allow-empty -m test` followed by `git log --show-signature -1`
proves the chain.

To rotate the key, generate a new SSH key item in `Signing`, set
`vars.signing.publicKey` and `vars.signing.item` to it, `mac apply`, and add
the new public key on GitHub as a signing key
(`gh ssh-key add --type signing`). A service account's vault access cannot
change after creation; a new vault needs a new service account.

Hosts this repository must not name go in `~/.ssh/config.d/` (directory mode
700, files 600). Home Manager's `~/.ssh/config` includes every file there.

### Repository secrets

Two repository secrets live in GitHub, never in this repo:

- `OPENCODE_ZEN_API_KEY` for AI Review.
- `UPDATE_APP_PRIVATE_KEY`, the private key of the update GitHub App that
  authors the two update workflows' PRs, with the App's client ID in the
  `UPDATE_APP_CLIENT_ID` repository variable. A `GITHUB_TOKEN`-authored PR
  would not run `check`, and only an App token gets its commits signed, so the
  workflows refuse to run without both and never fall back to `GITHUB_TOKEN`
  ([ADR 0005](adr/0005-updates.md)).

To recreate the App, register a private App on ranokay's account with
Contents and Pull requests set to Read and write, no webhook, and installation
only on this account; install it on `ranokay/dotfiles` alone. Then copy the
client ID from the App's page, generate a private key there, and run

```sh
gh variable set UPDATE_APP_CLIENT_ID -R ranokay/dotfiles --body <client-id>
gh secret set UPDATE_APP_PRIVATE_KEY -R ranokay/dotfiles < <key>.pem
```

and delete the downloaded `.pem`. The key does not expire. To rotate it,
generate a new key on the App's page, set the secret again, and delete the old
key there after the next update PR opens. A missing variable or secret makes
both workflows fail with an error naming it.

## 5. Manual checklist

Work through `docs/manual.md`. The short version: TCC permissions, Login Items
and Background Items for the Nix daemons, licences, iCloud, Touch ID, VS Code
sign-in.

macOS gates the Nix daemons in System Settings → General → Login Items &
Extensions after the first boot. Approve them, or the daemon will not start on
the next boot.

## 6. Verify

```zsh
mac doctor      # expect warnings for anything still manual
mac diff        # expect no drift, "casks to zap: none", "casks to upgrade: none", "formulae to uninstall: none", "taps to untap: none", "App Store apps to uninstall: none"
ls -la /opt/homebrew/Library/Taps                     # store links, not git checkouts
print -l $path | head -3                              # Nix first, no mise shims
(cd ~/Developer/factory && print -l $path | head -3)  # project tools first
```

`mac doctor` also warns when the local Determinate Nix is older than the
release `.github/workflows/check.yml` installs; upgrade it with
`sudo determinate-nixd upgrade`.

Reboot, then:

```sh
mac doctor      # the daemon check must now pass
```

## 7. If something is wrong

```sh
mac rollback              # lists generations, then activates the previous one
mac status                # current generation and system path
```

A generation is a complete previous system. Rolling back is not a repair, it
is a time machine for configuration.

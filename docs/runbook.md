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

## 3. Configuration

```sh
git clone https://github.com/ranokay/dotfiles.git ~/dotfiles
cd ~/dotfiles
nix run .#darwin-rebuild -- switch --flake .#mac
```

The first switch installs Home Manager, Homebrew, the shell, the `mac` tasks,
and every package and cask declared by the flake. App Store apps, licences and
manual exceptions remain on the checklist.

### Removing pre-Nix mise state

A machine that predates this configuration still has global mise installs and
shims under `~/.local/share/mise`. The shims no longer reach PATH
([ADR 0008](adr/0008-runtimes-and-path.md)), and every global tool is
Nix-owned or per project. The Factory secrets agent must already run on the
Nix `uv` ([ranokay/factory#321](https://github.com/ranokay/factory/issues/321),
fixed by [PR #324](https://github.com/ranokay/factory/pull/324)): the purge
deletes the mise Python it used to run on. Then, once the new generation is
verified:

```sh
mac clean --mise --dry-run   # list what would go
mac clean --mise             # delete installs and shims
mac clean --backups          # Home Manager's *.before-nix-darwin files
launchctl kickstart -k gui/$(id -u)/dev.factory.secrets; echo $?
test -n "$(launchctl getenv CONTEXT7_API_KEY)" && echo 'key present'
```

`mac clean --mise` reports the freed size and leaves the rest of
`~/.local/share/mise` alone. Mise recreates installs only for projects that
declare tools; run `exec zsh` in any shell that predates the purge.

## 4. Credentials

1. Install 1Password, sign in, enable the CLI integration.
2. Restore the SSH key from 1Password, or create a new one and add it to
   GitHub.
3. `gh auth login` — HTTPS, so agents and unattended pushes work.
4. Let Factory bootstrap store its service-account token in Keychain. Do not
   create a token file or export the token into the global environment.

## 5. Manual checklist

Work through `docs/manual.md`. The short version: TCC permissions, Login Items
and Background Items for the Nix daemons, App Store apps, licences, iCloud,
Touch ID, VS Code sign-in.

macOS gates the Nix daemons in System Settings → General → Login Items &
Extensions after the first boot. Approve them, or the daemon will not start on
the next boot.

## 6. Verify

```zsh
mac doctor      # expect warnings for anything still manual
mac diff        # expect no drift
print -l $path | head -3                              # Nix first, no mise shims
(cd ~/Developer/factory && print -l $path | head -3)  # project tools first
```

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

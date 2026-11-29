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

The first switch installs Home Manager, Homebrew, the shell and the `mac`
CLI. It does not install casks or apps: those are phase 2 of
`docs/plan.md`.

## 4. Credentials

1. Install 1Password, sign in, enable the CLI integration.
2. Restore the SSH key from 1Password, or create a new one and add it to
   GitHub.
3. `gh auth login` — HTTPS, so agents and unattended pushes work.
4. Put the Factory service-account token at `~/.config/factory/token` with
   mode `0600`. Never export it globally.

## 5. Manual checklist

Work through `docs/manual.md`. The short version: TCC permissions, Login Items
and Background Items for the Nix daemons, App Store apps, licences, iCloud,
Touch ID, VS Code sign-in.

macOS gates the Nix daemons in System Settings → General → Login Items &
Extensions after the first boot. Approve them, or the daemon will not start on
the next boot.

## 6. Verify

```sh
mac doctor      # expect warnings for anything still manual
mac diff        # expect no drift
```

Reboot, then:

```sh
mac doctor      # the daemon check must now pass
```

## 7. If something is wrong

```sh
mac rollback              # previous generation
darwin-rebuild --list-generations
```

A generation is a complete previous system. Rolling back is not a repair, it
is a time machine for configuration.

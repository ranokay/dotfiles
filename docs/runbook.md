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

### Existing Homebrew taps

A machine that already has Homebrew keeps its taps as mutable git checkouts.
The flake pins them instead and nix-homebrew replaces the whole
`/opt/homebrew/Library/Taps` directory with read-only store links, so it
refuses to activate over a real directory. `mac apply` and `mac update` stop
with this command before building anything; run it once, then activate:

```sh
mv /opt/homebrew/Library/Taps /opt/homebrew/Library/Taps.pre-nix
```

The old checkouts stay at `Taps.pre-nix` so they can be restored by hand if
needed. The one installed formula from a tap the flake does not pin,
`periphery-pro/tap/periphery-cli`, is replaced by the pinned release binary in
[`packages/periphery-cli.nix`](../packages/periphery-cli.nix)
([ADR 0016](adr/0016-pinned-release-binaries.md)); the one-time formula
cleanup below removes the Cellar copy. Restoring the old directory in place is
not a path: a real `Taps` directory blocks the next activation.

### Adopt the casks already installed

`brew bundle` adopts an existing app instead of downloading over it
(`Library/Homebrew/bundle/installer.rb`). The rules are in
[ADR 0007](adr/0007-homebrew.md): a cask without `auto_updates` refuses a
version mismatch, a `pkg` or `installer` cask runs its vendor installer, and
`--adopt` conflicts with `--force`.

Run this once on a machine that already has the apps, before `mac apply`:

```sh
# Android Studio is installed in ~/Applications; the cask targets
# /Applications, so move it into place first.
[ -d "$HOME/Applications/Android Studio.app" ] &&
  mv "$HOME/Applications/Android Studio.app" /Applications/

# Adopt in place: the app stays where it is and its data is untouched.
for cask in aldente android-studio expo-orbit helium-browser jetbrains-toolbox \
  macusb mole-app movist-pro obsidian raycast recordly transmission \
  visual-studio-code warp zed zen; do
  /opt/homebrew/bin/brew install --cask --adopt "$cask" ||
    printf 'adopt failed for %s; stop and check why before continuing\n' "$cask"
done

# These casks are older than the pinned cask and do not declare auto_updates,
# so adoption refuses; install the cask build over the app once.
for cask in easyfind mp3tag musicbrainz-picard rustdesk; do
  /opt/homebrew/bin/brew install --cask --force "$cask" ||
    printf 'reinstall failed for %s; fix it before continuing\n' "$cask"
done

# CuaDriver backs the running cua-driver MCP server: quit the agent host
# first, because --force replaces the app the server was launched from. The
# last two are pkg and installer casks and run their vendor installer with
# sudo.
/opt/homebrew/bin/brew install --cask --force cuadriver
/opt/homebrew/bin/brew install --cask tailscale-app
/opt/homebrew/bin/brew install --cask logi-options+

# Retire the stable T3 Code cask. Never add --zap: its zap list shares
# com.t3tools.t3code data with T3 Code (Nightly).
/opt/homebrew/bin/brew uninstall --cask --force t3-code
```

Then run the first switch below. Re-running an adopt loop is safe: a token
already in the Caskroom is skipped. If an adopt reports a version mismatch (two
bundles of the same version can still differ in build metadata), install that
one cask with `--force`. `--force` replaces the app bundle only; it does not
run a cask's `uninstall` stanza, so the reinstall neither quits an app nor
deletes its data.

### First switch

```sh
git clone https://github.com/ranokay/dotfiles.git ~/dotfiles
cd ~/dotfiles
nix run .#darwin-rebuild -- switch --flake .#mac
```

The first switch installs Home Manager, Homebrew, the shell, the `mac` tasks,
and every package, cask and App Store app declared by the flake. Licences and
manual exceptions remain on the checklist.

### Remove the formula leaves

`brew` is not on PATH by design, so the removal uses its absolute path. Run it
only after the first activation that installs the Nix replacements (`rtk`,
`periphery`, `exiftool`, `tesseract`), and only after each of those resolves
in `/etc/profiles/per-user/ranokay/bin`; the Homebrew copy must never be the
last owner. `mpv` has no replacement: Movist Pro, IINA and VLC play video. The first command is the replaced set, the second is
everything the verdicts dropped, and the last two finish the survivors.

```sh
/opt/homebrew/bin/brew uninstall --formula rtk periphery-cli exiftool tesseract-lang mpv
/opt/homebrew/bin/brew uninstall --formula autoconf-archive automake cmake cocoapods dylibbundler gnupg gpac libtool media-info meson mole nasm pkgconf protobuf python@3.13 qemu sqlcipher wavpack wimlib
/opt/homebrew/bin/brew autoremove
/opt/homebrew/bin/brew uninstall --formula autoconf ffmpeg libyaml tesseract
/opt/homebrew/bin/brew autoremove
```

`brew autoremove` never removes formulae installed on request, so after the
first pass four remain as leaves: `autoconf`, `ffmpeg`, `libyaml` and
`tesseract` (all their users are removed above). The second pass removes them
too and the last `autoremove` clears the dependency trees they kept. `mac
doctor` then reports `0 formula leaf(s)` and the `brew` row is `ok`.

### Remove the font casks

The four font casks the flake used to declare are gone from this machine. A
machine still running the old generation with `cleanup = "none"` keeps them
installed, and their files in `~/Library/Fonts` duplicate the families from
`/Library/Fonts/Nix Fonts`. The first apply with zap on removes them, because
they are no longer declared. The block below is the manual fallback for a
machine that wants them gone before that apply:

```sh
for cask in font-geist font-geist-mono font-jetbrains-mono font-jetbrains-mono-nerd-font; do
  /opt/homebrew/bin/brew list --cask "$cask" >/dev/null 2>&1 &&
    /opt/homebrew/bin/brew uninstall --cask "$cask"
done
system_profiler SPFontsDataType | rg -i 'family: (geist|jetbrains)'
```

`system_profiler` reads the same font registry as Font Book without a
Homebrew formula, so the check works on a machine that has no formulae.

This is a one-time migration, not a task: after it runs the block is a no-op
and `mac diff` reports `casks to zap: none`.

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

### Remove the retired app leftovers

The [#1](https://github.com/ranokay/dotfiles/issues/1) inventory retires Glaze
and Threadbear Runner. Their two launch agents and the Threadbear `tb` launcher
are no longer tolerated by `modules/home/mac/launchd-exceptions.nix` or
`modules/home/mac/manual-binaries.nix`, so `mac doctor` reports the `launchd` and
`installers` rows until they go. After the apps are removed (the removal list
in the [#1](https://github.com/ranokay/dotfiles/issues/1) decision), run this
once:

```sh
launchctl bootout gui/$(id -u)/app.glaze.macos.main.cross-app-broker 2>/dev/null || true
launchctl bootout gui/$(id -u)/com.mikerosoft.threadbear.runner 2>/dev/null || true
for file in \
  "$HOME/Library/LaunchAgents/app.glaze.macos.main.cross-app-broker.plist" \
  "$HOME/Library/LaunchAgents/com.mikerosoft.threadbear.runner.plist" \
  "$HOME/.local/bin/tb"; do
  if [ -e "$file" ] || [ -L "$file" ]; then mv "$file" "$HOME/.Trash/"; fi
done
```

`launchctl bootout` stops a loaded job; the files are what make `mac doctor`
keep warning. On a fresh machine the jobs and files do not exist, so the block
is a no-op.

OrbStack is retired as well ([ADR 0019](adr/0019-signing-and-ssh.md)). Its
privileged helper is a root launch daemon that uninstalling the app leaves
behind, and `launchd-exceptions.nix` no longer lists it. Remove it once, as
root:

```sh
sudo launchctl bootout system/dev.orbstack.OrbStack.privhelper 2>/dev/null || true
sudo rm -f /Library/LaunchDaemons/dev.orbstack.OrbStack.privhelper.plist \
  /Library/PrivilegedHelperTools/dev.orbstack.OrbStack.privhelper
```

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
5. Store the signing token in the login Keychain (see Commit signing).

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
mac diff        # expect no drift, "casks to zap: none", "formulae to uninstall: none", "taps to untap: none", "App Store apps to uninstall: none"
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

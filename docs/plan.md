# Plan: one Mac, declared once

This document is the design of record. It explains every ownership boundary,
why the machine is split the way it is, and what still has to happen before
the old hand-installed setup is gone. It is deliberately opinionated; the
review question is not "is this complete" but "is any of these boundaries
wrong".

## The brief

- Never fight over a file, a path or a version again.
- One command to see drift, one to fix it, one to check what Nix cannot see.
- Fast, quiet, developer-first: many CLI/TUI tools, a handful of GUI apps.
- Agentic work is the primary workload (Factory, OpenCode, Claude, Codex,
  T3 Code, MCP servers, worktrees).
- Agent CLIs must be no more than a day stale.
- Easy to restore from a wiped disk and easy to clean up.
- No Time Machine: 500 GB disk, ~78 GiB free, data lives in Mega.

## The three layers

| Layer | Tool | Owns |
| --- | --- | --- |
| System | `nix-darwin` | users, defaults, launchd, firewall, Homebrew casks |
| User | `home-manager` | dotfiles, shell, git, CLI tools, agent config |
| Daemon | Determinate Nix | the store, the daemon, GC, Nix upgrades |

Everything is pinned by `flake.lock` at `nixpkgs-unstable`,
`nix-darwin/master` and `home-manager/master`. All three move together once a
week, on purpose, by a human running `mac update`.

### Why unstable everywhere

A stable nix-darwin cannot track an unstable nixpkgs without lying about
`stateVersion`, and this machine wants current agent tooling. Pinning all
three to their moving branches and updating them in one commit is simpler than
maintaining a stable/unstable matrix for one host.

### Why Determinate Nix

It is already installed, it owns the daemon and the store, and its
`darwinModules.default` sets `nix.enable = false` so nix-darwin cannot fight
it. Consequence: **nix-darwin's GC and optimise options are off-limits.**
Determinate's own GC schedule applies. `mac clean` is the manual lever.

## Ownership: one artifact, one owner

| Artifact | Owner | How it changes |
| --- | --- | --- |
| CLI/TUI tools | nixpkgs (via Home Manager) | edit `modules/home/`, `mac apply` |
| Agent CLIs | `llm-agents` flake input | `mac agents sync`, nightly at 04:00 |
| GUI apps with a cask | `homebrew.casks` | edit, `mac apply` |
| GUI apps without a cask | pinned derivation, max five | edit, `mac apply` |
| App Store apps | human | `docs/manual.md` |
| Licences, accounts, TCC grants | human | `docs/manual.md` |
| Secrets | 1Password | never in this repo |
| Preferences | `system.defaults` **or** nix-plist-manager | edit one file only |
| Project runtimes | mise, per project | project's own `mise.toml` |

Rules that fall out of the table:

1. **Homebrew is a cask runner.** No formulae, ever. `brew` is deliberately
   absent from `PATH`, so `brew install` cannot shadow a Nix package. Drift is
   caught by `mac doctor`.
2. **No installer edits a shell rc file.** Home Manager owns `~/.zshenv` and
   `~/.zshrc`. An installer that appends to them is a bug; `mac doctor` fails
   on it.
3. **PATH lives in `~/.zshenv`**, written by Home Manager, never in
   `~/.zshrc`. `/etc/zshrc` is macOS's file and gets overwritten by updates;
   nothing here depends on it.
4. **No key in two files.** See "Preferences" below.
5. **No security feature is disabled** to make something work: SIP, FileVault,
   Gatekeeper and TCC stay on. Blockers become issues, not workarounds.

## Flake topology

```
nixpkgs-unstable ──┬── nix-darwin/master
                   ├── home-manager/master
                   ├── nix-plist-manager
                   └── llm-agents.nix        (daily agent binaries)
determinate ────────── nix daemon module
nix-homebrew ───────── pinned brew + taps
```

- Every input that can follow `nixpkgs` does, so there is exactly one nixpkgs
  in the lock file.
- `llm-agents` is the only input with its own update cadence. It is bumped
  alone, so an agent update never drags in a nixpkgs change.
- No overlays. A package that needs one is a package we do not need.
- `nix flake check` builds the darwin closure, so evaluation and build errors
  are caught before activation.

## Repository layout

```
flake.nix                 inputs, one host, checks
hosts/mac/default.nix     identity, user, Home Manager wiring
modules/darwin/           nix daemon, homebrew, defaults
modules/darwin/defaults/  typed system.defaults only
modules/home/             shell, git, per-user defaults, mac CLI
modules/home/agents/      claude, codex, opencode, MCP
scripts/                  mac, mac-doctor (shellcheck-clean)
docs/                     plan, runbook, manual checklist
```

No `packages/`: nothing here is worth packaging yet. No per-agent JSON files:
the Home Manager modules generate them.

## Preferences

macOS preferences are split in two, by capability, not by taste:

| File | Mechanism | Covers |
| --- | --- | --- |
| `modules/darwin/defaults/system.nix` | `system.defaults` | Dock, Finder, trackpad, screenshots, lock screen, Stage Manager, firewall, `.DS_Store` on network volumes |
| `modules/home/defaults.nix` | nix-plist-manager | Appearance, text input, keyboard navigation |

The split exists because `system.defaults` is typed and validated but
incomplete, while nix-plist-manager reaches untyped keys with live
verification. **A key is written by exactly one of them.** The two files carry
a comment listing their territory so a future edit does not duplicate a key.

Deliberately not set:

- Nothing that kills animation (`NSWindowResizeTime`, `launchanim`,
  `expose-animation-duration`). Fast is not the same as janky.
- No reduce-motion, no transparency or contrast changes.
- No security or privacy switch is turned off.
- No clock format, accent colour or wallpaper guess: those are taste, and the
  defaults are fine.

## Home Manager

- **zsh only**, with completion, autosuggestion, syntax highlighting,
  `starship`, `zoxide`, `fzf`, `direnv` + `nix-direnv`.
- **git** with delta, rebase-by-default, and a `gh` credential helper so
  unattended pushes cannot hang on a password prompt.
- **No global mise tools.** mise is for project runtimes only, with
  `auto_update = false`; each project commits `mise.toml` and `mise.lock`.
- **Home Manager backs up** any file it replaces to `*.before-nix-darwin`
  during migration. `mac clean` does not delete them; that is deliberate.

## Agents

Three CLIs: Claude Code, Codex, OpenCode. T3 Code is a cask.

**Binaries** come from the `llm-agents` input, which rebuilds daily. nixpkgs
never provides them, so a stale nixpkgs cannot pin an agent, and an agent
bump cannot change the rest of the system.

**Freshness** is a scheduled, reversible operation:

1. `mac agents sync` runs at 04:00 from a launchd agent.
2. It refuses to run if another rebuild is in flight, or if a Factory Run
   touched `~/.cache/factory/runs` in the last two hours.
3. It bumps **only** `llm-agents`, builds the closure, and runs
   `claude --version`, `codex --version`, `opencode --version` against the
   built profile.
4. Only then does it activate, commit `flake.lock`, and push.
5. Any failure restores `flake.lock` and leaves the running system alone.

**Config** is split by mutability:

| File | Treatment |
| --- | --- |
| `~/.claude/settings.json` | Home Manager merges declared keys, preserves the rest |
| `~/.claude.json` | Never touched: session and project state |
| `~/.codex/config.toml` | Home Manager merges declared keys, preserves the rest |
| `~/.config/opencode/opencode.json` | Left alone until the inventory lands, then owned whole |

MCP servers are declared once in `programs.mcp.servers` and flow into all
three CLIs through their `enableMcpIntegration` options. No CLI gets a
hand-maintained copy.

Factory hooks and plugins will arrive as a `homeModules.factory` input from
`ranokay/factory`, replacing `mise run bootstrap` writing agent config. That
needs a flake in the Factory repo; it is tracked as an issue, not a TODO here.

## Secrets

- 1Password service account for machine and agent use, scoped to a dedicated
  Factory vault.
- The token is a `0600` file read by the Factory runner. It is **not** a
  global environment variable, so no random process inherits it.
- The SSH agent is human-only. Agents use `gh` over HTTPS.
- Nothing secret is ever evaluated into the Nix store; the store is
  world-readable.

## The `mac` CLI

`mac` is the only supported mutation path. It is a `writeShellApplication`
with pinned `jq`, `git` and coreutils, so it behaves the same from a shell and
from launchd.

| Command | Does | Exit |
| --- | --- | --- |
| `mac status [--json]` | generation, lock age, repo dirt, agent versions, disk | 0 |
| `mac diff [--json]` | builds, diffs the closure against the running system | 0 clean, 1 drift |
| `mac apply` | `darwin-rebuild switch` | 0 |
| `mac update` | `nix flake update`, apply, commit and push the lock | 0 |
| `mac rollback` | lists generations, activates the previous one | 0 |
| `mac doctor [--json]` | the ten checks below | 0 clean, 1 findings |
| `mac clean` | GC older than 14 days, keep 5 generations, brew cleanup | 0 |
| `mac agents sync` | bump `llm-agents` only, smoke test, apply | 0 |
| `mac manual` | prints the human checklist | 0 |
| `mac restore` | prints the from-scratch runbook | 0 |

## `mac doctor`

Nix can only vouch for what it wrote. The other half:

| Check | Catches |
| --- | --- |
| `path` | a directory earlier in PATH shadowing a Nix binary |
| `bundles` | the same app installed twice (Nix + cask + dmg) |
| `brew` | casks and formulae drifting from the declaration |
| `rc` | an installer editing `~/.zshrc` or friends |
| `defaults` | a preference changed by an app after activation |
| `agents` | `.claude.json` becoming managed, or a managed file becoming real |
| `nix` | store unreachable, daemon down, `/nix` unwritable, no lock |
| `disk` | free space and `/nix/store` size |
| `manual` | FileVault, Xcode CLT, 1Password, SSH key |
| `installers` | stale `.dmg`/`.pkg` in `~/Downloads` |

## Update ritual

Weekly, deliberate:

```sh
mac update      # flake update, build, switch, commit, push
mac doctor
```

Daily, automatic: agent binaries only, at 04:00, with a build and smoke test
before activation.

Rollback is always one generation away: `mac rollback`. Five generations are
kept; everything older is collected.

## Restore

`docs/runbook.md` is the whole procedure: admin user and FileVault, Xcode CLT,
Determinate Nix, clone and switch, then 1Password, SSH and `gh`, then the
manual checklist, then `mac doctor` twice around a reboot. There is no Time
Machine step; the repo is the config backup and Mega is the data backup.

## What is deliberately absent

| Not doing | Why |
| --- | --- |
| Impermanence | No darwin support; hand-rolling it on macOS buys nothing |
| Time Machine | Disk budget; data is in Mega, config is in git |
| Rosetta | arm64-only host, macOS 27 is the last release with it |
| Global mise tools | 20 tools pinned to `latest` is the problem, not the solution |
| A custom GUI app | Deferred until the CLI contract is boring |
| Homebrew formulae | Casks only; formulae are Nix's job |
| `brew bundle dump` | It would import the mess we are removing |

## Migration phases

**Phase 0 — done.** Probe the machine, decide every boundary, wipe the old
repo.

**Phase 1 — this commit.** Flake skeleton, one host, the defaults split, the
`mac` CLI and doctor, the docs. No packages, no casks: activation is a no-op
that installs Nix's own tooling and rewrites preferences.

**Phase 2 — inventory.** Add the curated list below, one owner per tool, and
turn `homebrew.onActivation.cleanup` from `"none"` to `"uninstall"`.

**Phase 3 — cutover.** Run `darwin-rebuild switch`, fix what the first
activation reveals, keep the old hand-installed state on disk for a week.

**Phase 4 — hardening.** Remove the old `.zshrc` contamination, prune the 159
Homebrew formulae to zero, file the Factory flake input, and only then delete
the backups.

### Phase 2 inventory (proposal, not yet in the flake)

CLI/TUI from nixpkgs: `ripgrep`, `fd`, `bat`, `eza`, `zoxide`, `fzf`,
`starship`, `atuin`, `direnv`, `nix-direnv`, `jq`, `yq`, `tealdeer`, `delta`,
`lazygit`, `btop`, `duf`, `trash-cli`, `neovim`, `tree-sitter`, `shellcheck`,
`shfmt`, `nixfmt`, `statix`, `deadnix`, `pre-commit`, `just`, `mise`, `gh`,
`glab`, `awscli2`, `kubectl`, `helm`, `terraform`, `nodejs`, `bun`, `uv`,
`python3`, `go`, `rustup`, `gcc`, `pkg-config`.

Casks: `1password`, `1password-cli`, `t3-code`, `visual-studio-code`,
`ghostty`, `raycast`, `microsoft-teams`, `zoom`, `signal`, `spotify`,
`rectangle`, `kaku`.

Manual: App Store apps, licences, TCC grants, iCloud, Touch ID, VS Code
sign-in.

Each line is subject to the ownership table: if a cask and a nixpkgs package
both exist, nixpkgs wins unless the app needs its own updater.

## Verification

- `nix flake check` — formatting, statix, deadnix, shellcheck, evaluation and
  a build of the darwin closure.
- `nix flake check --no-build` in CI on `macos-latest`.
- `mac doctor` on the real machine, before and after the first activation.
- The first `mac apply` is a no-op by design, which is what makes it safe to
  review before running.

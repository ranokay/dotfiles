# AGENTS.md

This repository is the whole configuration of one Mac. `nix flake check` is
the gate; nothing else is authoritative. Design decisions and their rejected
alternatives live in [docs/adr/](docs/adr/); an ADR whose decision is not
built yet links the issue that lands it.

## Commands

- `mise run check` — format check, lint checks, full flake evaluation and a
  build of the darwin closure. Must pass before any commit is pushed.
- `mise run fmt` — format with `nixfmt`.
- `mac diff` — what would change on this machine.
- `mac apply` — build and activate (sudo, Touch ID). Never run this from CI.
- `scripts/bump-mise.sh` — bump mise's pinned release binary to the latest
  release ([ADR 0016](docs/adr/0016-pinned-release-binaries.md)).
- `scripts/bump-periphery.sh` — the same for the pinned Periphery Pro binary.
- `.github/workflows/update-*.yml` — the only path that commits `flake.lock`
  ([ADR 0005](docs/adr/0005-updates.md)); the daily workflow also runs
  `scripts/bump-mise.sh` and `scripts/bump-periphery.sh`. `mac update` may move
  the lock in the working tree for a manual commit and stays manual.

`mac` is a zsh function that forwards `mac <sub> …` to
`mise run mac:<sub> -- …`. Every subcommand is a mise file task in
`mise-tasks/mac/`; Home Manager links those files to
`~/.config/mise/tasks/mac/`, so `mise run mac:doctor` works everywhere, and the
repo copy wins inside `~/dotfiles`. `mac doctor` and `mac clean` read
`~/.config/mac/expected.json`, which Home Manager writes from the evaluated
configuration; `mac diff` builds the same expectations for the next
configuration. `doctor` also reads the root-owned status file declared by
`vars.spotlightStatus` that activation writes.

Git hooks come from `hk.pkl`: pre-commit lints staged files with the flake's
`lintTools`, pre-push runs `mise run check`. The global `hook.hk-*` entries
are declared in `modules/home/git.nix`; `hk install` is not used.

## Layout

| Path | Owns |
| --- | --- |
| `flake.nix` | Inputs, the single `mac` host, `lintTools`, the devShell and the flake checks |
| `vars/` | Machine identity: username, full name, email, home directory, hostname; and machine policy switches such as `homebrewZap`, `spotlightPaths` and `spotlightStatus` |
| `packages/` | Pinned upstream release binaries: `mise` and Periphery Pro ([ADR 0016](docs/adr/0016-pinned-release-binaries.md)) |
| `lib/` | Evaluation helpers the flake checks use, such as cask membership |
| `hosts/mac/` | nix-darwin settings, the user, Home Manager wiring |
| `modules/darwin/` | Nix daemon, Homebrew, system defaults |
| `modules/darwin/defaults/` | `system.nix` (typed `system.defaults` and `CustomSystemPreferences`), `plist.nix` (nix-plist-manager) and `spotlight.nix`/`spotlight.sh` (root activation that excludes `/nix` and `~/Developer`) |
| `modules/home/` | Shell, git, per-user defaults, the `mac` tasks and expectations |
| `modules/home/agents/` | Claude Code, Codex, OpenCode, MCP |
| `.github/workflows/` | The `check` gate (budget, then `nix flake check`), the two update PR workflows, AI Review and the blocked notifier |
| `scripts/` | `bump-mise.sh`, `bump-periphery.sh`, `build-budget.sh` with its allowlist, `check-update-token.sh`; shellcheck-clean bash |
| `mise-tasks/mac/` | One mise file task per `mac` subcommand; `_lib` is shared code, `doctor` reads the generated expectations and the Spotlight status |
| `tests/` | Fixture checks the flake gate runs (generation retention, tap preflight, cask membership, Homebrew cleanup, doctor Homebrew rows, mise activation, build budget, diff truncation, lock age, Spotlight status and volumes) |
| `docs/` | Architecture decisions, restore runbook, manual checklist |

## Rules

1. **One owner per artifact.** A tool comes from exactly one of: nixpkgs, the
   `llm-agents` input, a pinned upstream release binary in `packages/`, a
   Homebrew cask, or a human. Never two.
2. **No Homebrew formulae.** Homebrew runs casks only. The pinned `brew`
   launcher is on PATH, but Homebrew's own bin directory is not, so an
   installed formula cannot shadow a Nix package. Taps are pinned in
   `flake.lock` and read-only, so `brew tap` is not how a tap is added.
3. **No PATH edits outside Home Manager.** `~/.zshenv` and `~/.zshrc` are
   Home Manager files. An installer that wants to edit them is a bug; report it.
4. **No key in two places.** A preference lives in exactly one of
   `modules/darwin/defaults/system.nix` (typed `system.defaults`),
   `modules/darwin/defaults/plist.nix` (system-level nix-plist-manager), or
   `modules/home/defaults.nix` (per-user nix-plist-manager), never two. Check
   before adding. Spotlight exclusions are system state, not preferences, and
   [ADR 0017](docs/adr/0017-spotlight-exclusions.md) owns them.
5. **Never disable a security feature** (SIP, FileVault, Gatekeeper, TCC) to
   make something work. File an issue instead.
6. **No animation-killing defaults.** Do not set `NSWindowResizeTime`,
   `launchanim` or similar to make the UI feel faster.
7. **No plan or todo files.** Work lives in GitHub issues; this file describes
   conventions only.

## Adding things

| Want | Do |
| --- | --- |
| CLI or TUI tool | Add to `modules/home/` packages, from nixpkgs |
| Fast-moving CLI nixpkgs lags | Pinned upstream release binary in `packages/`, see ADR 0016 |
| Proprietary CLI published as a GitHub release | Pinned release binary in `packages/` (see `periphery-cli`); the flake's `allowUnfreePredicate` names only that package |
| GUI app with a cask | Add to `homebrew.casks` in `modules/darwin/homebrew.nix`. A cask outside homebrew-cask also needs its tap pinned in the flake, declared in `nix-homebrew.taps` and trusted in `nix-homebrew.trust`. Anything installed with `brew install --cask` that this list does not declare is uninstalled, with its `zap` data, at the next `mac apply`; `mac apply` and `mac rollback` list every removal and ask first, and outside a terminal they exit 1 unless `--allow-cleanup` is passed; to try an app, declare it or remove it before then |
| GUI app without a cask | Pinned derivation, max five; otherwise `docs/manual.md` |
| Font | Add to `fonts.packages` in `hosts/mac/default.nix`, from nixpkgs; never a cask |
| App Store app | Add to `homebrew.masApps` after signing in to the App Store ([docs/runbook.md](docs/runbook.md)); no Homebrew formula is involved. While `masApps` is non-empty, an App Store app not in it is uninstalled at the next `mac apply`; `mac apply` and `mac rollback` list every removal and ask first, and outside a terminal they exit 1 unless `--allow-cleanup` is passed; to try one, declare it or remove it before then |
| Agent CLI | Add to the `llm-agents` input usage in `modules/home/agents/` (this is also where `rtk`, the Claude Code hook binary, comes from) |
| Linter or formatter for hooks | The flake's `lintTools`/devShell, never a global package ([ADR 0008](docs/adr/0008-runtimes-and-path.md)) |
| Preference | Decide the file by rule 4, then add it |
| Secret | Never in this repo; see `docs/runbook.md` |

## Conventions

- Nix files are `nixfmt`-formatted; bash is `shellcheck`-clean under
  `set -euo pipefail`.
- Tasks and scripts return `0` clean, `1` drift or findings, `2` error.
- Every new preference gets a comment saying why, not what.

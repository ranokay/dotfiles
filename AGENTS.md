# AGENTS.md

This repository is the whole configuration of one Mac. `nix flake check` is
the gate; nothing else is authoritative. Design decisions and their rejected
alternatives live in [docs/adr/](docs/adr/); an ADR whose decision is not
built yet links the issue that lands it.

## Commands

- `mise run check` — `scripts/check.sh`: the build budget, then
  `nix flake check` (formatting, lint, fixture checks and a build of the
  darwin closure). CI and pre-push run the same script. Must pass before any
  commit is pushed.
- `mise run fmt` — `nix fmt`: every formatter in `treefmt.nix`
  ([ADR 0018](docs/adr/0018-formatting.md)).
- `mac diff` — what would change on this machine.
- `mac apply` — build and activate (sudo, Touch ID). Never run this from CI.
  It and `mac rollback` list the Homebrew removals and ask first; outside a
  terminal they exit 1 unless `--allow-cleanup` is passed.
- `scripts/bump-release.sh <mise|periphery|macbar|thymer|all>` — move a
  pinned release to its newest release
  ([ADR 0016](docs/adr/0016-pinned-release-binaries.md)).
- `.github/workflows/update-*.yml` — the only path that commits `flake.lock`
  updates ([ADR 0005](docs/adr/0005-updates.md)); the daily workflow also runs
  `scripts/bump-release.sh all`. `mac update` may move the lock in the working
  tree for a manual commit and stays manual. Adding or removing an input
  changes the lock in the same commit.

`mac` is a program in the Home Manager profile, so bash and agents can run it;
`mac <sub> [flags]` runs the task file with the `usage_*` variables
`mise run mac:<sub>` would set, and `mac` alone prints help generated from the
tasks' `#MISE description` and `#USAGE` lines. Every
subcommand is a mise file task in
`mise-tasks/mac/`; Home Manager links those files to
`~/.config/mise/tasks/mac/`, so `mise run mac:doctor` works everywhere, and the
repo copy wins inside `~/dotfiles`. Inside a linked git worktree of it, `mac`
runs that worktree's tasks on that worktree's flake, so `mac diff` there
previews the branch; `diff`, `apply`, `rollback` and `update` say so on
stderr, and `mac apply --pull` refuses there. `mac doctor` and `mac clean` read
`~/.config/mac/expected.json`, which Home Manager writes from the evaluated
configuration; `mac diff` builds the same expectations for the next
configuration. `doctor` also reads the root-owned status file declared by
`vars.spotlightStatus` that activation writes and the login items dump
declared by `vars.loginItemsDump` that a root launchd daemon writes.
`mac inventory` prints `~/.config/mac/inventory.json`, macbar's map of
everything declared, which Home Manager writes the same way.

Git hooks come from `hk.pkl`: pre-commit runs the devShell's `treefmt` on
staged files, pre-push runs `mise run check`. The global `hook.hk-*` entries
are declared in `modules/home/git.nix`; `hk install` is not used.

## Layout

| Path                          | Owns                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| ----------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `flake.nix`                   | Inputs, the single `mac` host, `lintTools` and the devShell; the host's package set is the flake's only nixpkgs                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `treefmt.nix`                 | Every formatter and file linter: `nix fmt`, the `formatting` check and pre-commit ([ADR 0018](docs/adr/0018-formatting.md))                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `vars/`                       | Machine identity: username, full name, email, home directory, hostname; and machine policy switches such as `homebrewZap`, `spotlightPaths`, `spotlightStatus`, `loginItemsDump`, `power` and `xcode`                                                                                                                                                                                                                                                                                                                                                                              |
| `packages/`                   | Pinned upstream release binaries: `mise` and Periphery Pro ([ADR 0016](docs/adr/0016-pinned-release-binaries.md)), and the macbar ([ADR 0020](docs/adr/0020-macbar.md)) and Thymer ([ADR 0016](docs/adr/0016-pinned-release-binaries.md)) app bundles                                                                                                                                                                                                                                                                                                                              |
| `lib/`                        | Evaluation helpers, such as cask membership and the reason comment above a setting                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `hosts/mac/`                  | The host: its identity, its package set and unfree allowlist, the user, Home Manager wiring                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `modules/darwin/`             | Nix daemon, Homebrew, fonts, Touch ID for sudo, zsh's global compinit, power settings per source (`pmset`), selecting the hand-installed Xcode and running its first launch, what the closure leaves out                                                                                                                                                                                                                                                                                                                                                                           |
| `modules/darwin/defaults/`    | `system.nix` (typed `system.defaults` and `CustomSystemPreferences`) and `plist.nix` (nix-plist-manager)                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `modules/darwin/spotlight/`   | Root activation that excludes `/nix` and `~/Developer` from Spotlight and records the result ([ADR 0017](docs/adr/0017-spotlight-exclusions.md))                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `modules/darwin/login-items/` | Root launchd daemon that writes sfltool's login items dump for `mac doctor` ([ADR 0021](docs/adr/0021-login-items-dump.md))                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `modules/home/`               | Shell, git, commit signing and `~/.ssh/config` ([ADR 0019](docs/adr/0019-signing-and-ssh.md)), per-user defaults, and macbar: `macbar.nix` declares its launchd agent, its declared settings, the Warp Tab Configs and Terminal `.command` scripts its menu opens ([ADR 0020](docs/adr/0020-macbar.md), [ADR 0022](docs/adr/0022-macbar-preferences.md)), and `macbar.json` holds the preferences its Settings window edits                                                                                                                                                        |
| `modules/home/mac/`           | The `mac` program and its completion, the task links, the expectations, the inventory, the launchd, manual-binary and manual-app exception lists, and the settings macOS reads only at login                                                                                                                                                                                                                                                                                                                                                                                       |
| `modules/home/agents/`        | Claude Code, Codex, OpenCode, MCP                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `.github/workflows/`          | The `check` gate (budget, then `nix flake check`), the two update PR workflows, AI Review and the blocked notifier                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `scripts/`                    | `check.sh` (the gate), `bump-release.sh`, `build-budget.sh` with its allowlist, `check-update-token.sh`; shellcheck-clean bash                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `mise-tasks/mac/`             | One mise file task per `mac` subcommand; `_lib` is shared code, `doctor` reads the generated expectations, the Spotlight status and the login items dump                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `checks/`                     | The flake checks: one helper that runs a test over only the files it reads (`lib.fileset`), plus eval tests ([ADR 0011](docs/adr/0011-build-time.md)) and the workaround canaries                                                                                                                                                                                                                                                                                                                                                                                                  |
| `tests/`                      | Fixture checks the flake gate runs (nh retention arguments, tap preflight, cask membership as an eval test, Homebrew cleanup, doctor Homebrew, defaults, power, Xcode, firewall, apps and login rows reading a login items dump, settings read at login, restore paging, apply activation, mise activation, build budget, the bump release script, dix diff and nom progress, lock age, Spotlight status, volumes and privacy list, workaround IDs and fields, the global hk hooks, the inventory and setting reasons, the JSON schemas against real output and the docs examples) |
| `docs/`                       | Architecture decisions, the mac JSON schemas, restore runbook, manual checklist, upstream workarounds                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |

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
   [ADR 0017](docs/adr/0017-spotlight-exclusions.md) owns them. macbar's own
   preferences live only in `modules/home/macbar.json`, written by its
   Settings window ([ADR 0022](docs/adr/0022-macbar-preferences.md)).
5. **Never disable a security feature** (SIP, FileVault, Gatekeeper, TCC) to
   make something work. File an issue instead.
6. **No animation-killing defaults.** Do not set `NSWindowResizeTime`,
   `launchanim` or similar to make the UI feel faster.
7. **No plan or todo files.** Work lives in GitHub issues; this file describes
   conventions only.
8. **No workaround of an official way.** Use the project's own option,
   package or documented command. Only an upstream defect, a missing option,
   or a requirement of this machine that rules the official way out
   justifies another way, and each one is an entry in
   [docs/workarounds.md](docs/workarounds.md).

## Adding things

| Want                                          | Do                                                                                                                                                                                                                                                                                                                                                               |
| --------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| CLI or TUI tool                               | Add to `modules/home/` packages, from nixpkgs                                                                                                                                                                                                                                                                                                                    |
| Fast-moving CLI nixpkgs lags                  | Pinned upstream release binary in `packages/`, see ADR 0016                                                                                                                                                                                                                                                                                                      |
| Proprietary CLI published as a GitHub release | Pinned release binary in `packages/` (see `periphery-cli`); the host's `allowUnfreePredicate` in `hosts/mac` names it and the 1Password CLI, and the flake's packages and checks share that package set                                                                                                                                                          |
| GUI app with a cask                           | Add to `homebrew.casks` in `modules/darwin/homebrew.nix`. A cask outside homebrew-cask also needs its tap pinned in the flake, declared in `nix-homebrew.taps` and trusted in `nix-homebrew.trust`. Cleanup removes an undeclared cask with its data at the next `mac apply` ([ADR 0007](docs/adr/0007-homebrew.md)), so to try an app, declare it               |
| GUI app without a cask                        | Pinned derivation, max five; otherwise `docs/manual.md`                                                                                                                                                                                                                                                                                                          |
| Font                                          | Add to `fonts.packages` in `modules/darwin/fonts.nix`, from nixpkgs. A `font-*` cask fails evaluation ([ADR 0007](docs/adr/0007-homebrew.md))                                                                                                                                                                                                                    |
| App Store app                                 | Add to `homebrew.masApps` after signing in to the App Store ([docs/runbook.md](docs/runbook.md)); no Homebrew formula is involved. While `masApps` is non-empty, cleanup removes an undeclared App Store app the same way ([ADR 0007](docs/adr/0007-homebrew.md))                                                                                                |
| Agent CLI                                     | Add to the `llm-agents` input usage in `modules/home/agents/` (this is also where `rtk`, the Claude Code hook binary, comes from)                                                                                                                                                                                                                                |
| MCP server                                    | `programs.mcp.servers` in `modules/home/agents/mcp.nix`, which all three agents read; a secret is an env file reference to a 0600 file outside the repo, never a value                                                                                                                                                                                           |
| Linter or formatter                           | `treefmt.nix` for anything that reads files; the flake's `lintTools` for the rest. A global install would give the tool a second owner ([ADR 0008](docs/adr/0008-runtimes-and-path.md), [ADR 0018](docs/adr/0018-formatting.md))                                                                                                                                 |
| Preference                                    | Decide the file by rule 4, then add it. One macOS reads only at login also goes in `modules/home/mac/at-login.nix`, so `mac apply` asks for a logout when it changes                                                                                                                                                                                             |
| Secret                                        | Never in this repo; see `docs/runbook.md`                                                                                                                                                                                                                                                                                                                        |
| Workaround                                    | Only under rule 8: an entry in [docs/workarounds.md](docs/workarounds.md) with the next WA ID, its kind, the upstream link, the removal condition, how a removed reason is noticed (a canary in `checks/workaround-canaries.nix` where a machine can see it) and the review date; the code comment cites the ID, and the `workarounds` check holds them together |

## Conventions

- Every file is formatted by `nix fmt`; bash is `shfmt -i 2 -ci` and
  `shellcheck`-clean under `set -euo pipefail`.
- Tasks and scripts return `0` clean, `1` drift or findings, `2` error.
- Every new preference gets a comment saying why, not what, directly above it
  or above its group; `mac inventory` shows it, and the `settings-why` check
  fails without it.
- Comments keep the reason, not the history: how a decision came about
  belongs in its ADR and the commit message.

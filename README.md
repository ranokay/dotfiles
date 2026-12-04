# dotfiles

## What this is

This repository declares one Apple Silicon Mac (host `mac`,
`aarch64-darwin`): nix-darwin for the system and Home Manager for the user, on
`nixpkgs-unstable` and pinned by `flake.lock`. Determinate Nix owns the
daemon, store and Nix upgrades; Homebrew is reduced to a cask runner.

It is not a portable template, on purpose. The host, user, casks and App Store
apps are one machine's, and the flake stays small enough to read.

## Principles

- **One owner per artifact.** nixpkgs, the `llm-agents` input, a pinned release
  binary, a Homebrew cask or a human owns each tool; never two
  ([ADR 0001](docs/adr/0001-nix-first-ownership.md)).
- **Homebrew is a cask runner.** No formulae; the cask taps are pinned in
  `flake.lock`, and activation cleans up to exactly the declared list
  ([ADR 0007](docs/adr/0007-homebrew.md)).
- **No global runtime managers or shims.** PATH is Nix first; mise exists per
  project, not as a shim layer
  ([ADR 0008](docs/adr/0008-runtimes-and-path.md)).
- **Routine updates are reviewed CI PRs.** The scheduled workflows move
  `flake.lock` and the pinned binaries under a build budget
  ([ADR 0005](docs/adr/0005-updates.md),
  [ADR 0011](docs/adr/0011-build-time.md)).
- **Opaque state stays mutable.** Declared agent keys are merged in; app-owned
  settings and sessions stay mutable, and app state is rebuilt by hand, never
  snapshotted ([ADR 0002](docs/adr/0002-agent-configuration-ownership.md),
  [ADR 0013](docs/adr/0013-app-state.md)).

## Architecture

```mermaid
flowchart TD
    flake["flake.nix, pinned by flake.lock"] --> darwin["nix-darwin<br/>system, defaults, casks,<br/>App Store apps, Spotlight"]
    flake --> home["Home Manager<br/>shell, git, packages, agents,<br/>mac tasks"]
    darwin --> machine["this Mac"]
    home --> machine
    home --> expected["~/.config/mac/expected.json"]
    expected --> doctor["mac doctor"]
    doctor --> machine
    flake -. builds .-> diff["mac diff"]
    diff -. compares .-> machine
```

Home Manager writes `expected.json` from the evaluated configuration, so
`mac doctor` audits the machine against what activation wrote. `mac diff`
builds the next closure from the flake and compares it with the running
system.

## What's managed

- System settings and defaults, and Spotlight exclusions at activation
  ([ADR 0017](docs/adr/0017-spotlight-exclusions.md)).
- CLI and TUI tools from nixpkgs, plus `mise` and Periphery Pro from pinned
  upstream releases ([ADR 0016](docs/adr/0016-pinned-release-binaries.md)).
- Homebrew casks from pinned taps, and the App Store apps.
- Fonts, from nixpkgs through nix-darwin.
- zsh and git.
- Claude Code, Codex and OpenCode from the `llm-agents` input, with MCP
  servers declared once for all three
  ([ADR 0002](docs/adr/0002-agent-configuration-ownership.md)).
- launchd jobs the flake declares, and the installer-owned exceptions that
  `mac doctor` tolerates by label.
- The `mac` tasks, and the `expected.json` that `mac doctor` and `mac clean`
  read.

Deliberately not managed: TCC grants, licences, sign-ins, the App Store
account, app-owned state, apps outside both Nix and Homebrew and launchd jobs
owned by their installers. They are rebuilt by hand after a restore; see
[`docs/manual.md`](docs/manual.md).

## Daily workflow

| Command | What it does |
| --- | --- |
| `mac status` | Current generation, lock age, agent versions and disk. |
| `mac diff` | Drift and removals the next activation would apply. |
| `mac apply` | Build and activate (sudo, Touch ID). |
| `mac doctor` | Audit the machine against the generated expectations. |
| `mac clean` | Clean caches, generations, mise state or backups. |
| `mac rollback` | Activate the previous generation (sudo). |

When there is a removal set, `mac apply` and `mac rollback` print it for the
closure they are about to activate and wait for confirmation. Because cleanup
is `zap`, any cask missing from `homebrew.casks` is uninstalled with its data,
and any App Store app missing from `homebrew.masApps` is uninstalled while
that list is non-empty. In that case they exit 1 outside a terminal unless
`--allow-cleanup` is passed
([ADR 0007](docs/adr/0007-homebrew.md)).

## Updates

Two scheduled workflows open the only PRs that move `flake.lock`
([ADR 0005](docs/adr/0005-updates.md)):

- [`update-llm-agents.yml`](.github/workflows/update-llm-agents.yml) runs
  daily and moves the `llm-agents` input, the pinned mise release and the
  pinned Periphery Pro release
  ([ADR 0016](docs/adr/0016-pinned-release-binaries.md)).
- [`update-flake-inputs.yml`](.github/workflows/update-flake-inputs.yml) runs
  weekly (Monday) and moves every other root input, including nixpkgs,
  nix-darwin, Home Manager and the Homebrew taps; the list comes from
  `flake.lock`.

Each workflow opens one PR; the PR runs `check` and is merged by hand.
`mise run check` is the local gate: formatting, lints, the fixture checks and
the full darwin closure. CI runs the build budget before the same
`nix flake check`, so an update that would compile outside the allowlist fails
first ([ADR 0011](docs/adr/0011-build-time.md)). `mac update` is the manual
path: it moves `flake.lock` in the working tree and applies it, but never
commits.

## Restore and docs

- [Restoring a wiped Mac](docs/runbook.md): the from-scratch path, including
  the first switch and the one-time adoption steps.
- [Manual checklist](docs/manual.md): what only a human can do — TCC,
  licences, sign-ins, and the apps and jobs Nix cannot own.
- [Architecture decisions](docs/adr/): the context, decision, rejected
  alternatives and consequences behind each choice.
- [`mac` JSON output](docs/json.md): the shapes `mac status`, `mac diff` and
  `mac doctor` keep with `--json`.
- [AGENTS.md](AGENTS.md): the agent and contributor contract, including the
  rules for adding things.

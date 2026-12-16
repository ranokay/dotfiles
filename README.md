<div align="center">

# dotfiles

**One Mac, declared in Nix.**<br>
Rebuild it from a wiped disk, see every change before it lands, and keep it
free of leftovers.

[![check](https://github.com/ranokay/dotfiles/actions/workflows/check.yml/badge.svg)](https://github.com/ranokay/dotfiles/actions/workflows/check.yml)
![Apple Silicon](https://img.shields.io/badge/macOS-Apple%20Silicon-000000?logo=apple)
![nix-darwin](https://img.shields.io/badge/nix--darwin-Home%20Manager-5277C3?logo=nixos&logoColor=white)

</div>

> [!NOTE]
> This is the configuration of one machine, not a template. Borrow anything
> you like; the host, the user and the app list are mine.

## The everyday loop

```sh
mac diff     # what would change, including anything cleanup would remove
mac apply    # build and switch (Touch ID)
mac doctor   # check the machine still matches the configuration
```

`mac` on its own prints every command:

| Command         | What it does                                                                          |
| --------------- | ------------------------------------------------------------------------------------- |
| `mac status`    | Current generation, `flake.lock` age, agent versions and disk.                        |
| `mac diff`      | Build the configuration and compare it with the running Mac.                          |
| `mac apply`     | Build and activate. Lists removals and asks first. `--pull` fast-forwards main first. |
| `mac doctor`    | Audit the Mac against what the configuration expects.                                 |
| `mac inventory` | Count the apps, settings, agents and services declared.                               |
| `mac rollback`  | Go back to an earlier generation.                                                     |
| `mac clean`     | Remove caches, old generations and leftovers.                                         |
| `mac update`    | Move `flake.lock` locally and apply it, without committing.                           |
| `mac manual`    | Print the checklist only a human can do.                                              |
| `mac restore`   | Walk the restore runbook step by step.                                                |
| `mac updates`   | Open update PRs, and commits on `main` not applied yet.                               |

`status`, `diff`, `doctor`, `updates` and `inventory` also take `--json`
([shapes](docs/json.md)).

[macbar](https://github.com/ranokay/macbar) reads that JSON and shows the
result as a menu bar icon: a problem, something to do, or all clear. Its menu
opens `mac apply`, `mac diff` and `mac doctor` in Warp or Terminal, its
Settings window edits its preferences in `modules/home/macbar.json`
([ADR 0022](docs/adr/0022-macbar-preferences.md)), and a launchd agent starts
it at login ([ADR 0020](docs/adr/0020-macbar.md)).

## What's inside

| Layer           | Handles                                                                                    |
| --------------- | ------------------------------------------------------------------------------------------ |
| nix-darwin      | System settings, Touch ID for `sudo`, fonts, Spotlight exclusions, Homebrew and App Store. |
| Home Manager    | zsh, git and commit signing, SSH, CLI tools, per-user preferences, the `mac` command.      |
| `llm-agents`    | Claude Code, Codex and OpenCode, with MCP servers declared once for all three.             |
| Homebrew        | GUI apps only, as casks from taps pinned in `flake.lock`.                                  |
| Determinate Nix | The Nix daemon, the store and Nix's own upgrades.                                          |
| You             | Sign-ins, licences and privacy permissions: see the [manual checklist](docs/manual.md).    |

## How a change reaches the Mac

```mermaid
flowchart LR
    edit["Your change"] --> pr["Pull request"]
    bots["Update workflows"] --> pr
    pr --> check["check<br/>builds the whole system"]
    check --> merge["Merge"]
    merge --> apply["mac diff<br/>mac apply"]
    apply --> doctor["mac doctor"]
```

Every change lands on `main` through a pull request, and `check` builds the
full system on a macOS runner before it can merge. The same gate runs locally
as `mise run check` and before every push.

Updates arrive the same way. Each workflow keeps a single PR open and updates
it when something newer comes out, so there is never a backlog to close:

- **Daily:** Claude Code, Codex and OpenCode (the `llm-agents` input), plus
  the pinned mise, Periphery Pro, macbar and Thymer releases.
- **Weekly, on Mondays:** nixpkgs, nix-darwin, Home Manager, the Homebrew taps
  and every other input.

If an update would compile something on the Mac instead of downloading it,
`check` fails before the full build
([ADR 0011](docs/adr/0011-build-time.md)). Nothing installs itself: the Mac
changes only when you run `mac apply`.

## House rules

- **One owner per tool.** Each tool comes from exactly one of nixpkgs,
  `llm-agents`, a pinned release, a Homebrew cask or a human
  ([ADR 0001](docs/adr/0001-nix-first-ownership.md)).
- **Homebrew runs casks only.** No formulae, and `brew` can never shadow a Nix
  package ([ADR 0007](docs/adr/0007-homebrew.md)).
- **Undeclared means removed.** `mac apply` uninstalls casks (with their data)
  and App Store apps the configuration doesn't list, after showing you the
  list ([ADR 0007](docs/adr/0007-homebrew.md)).
- **Runtimes have one owner.** The few runtimes the machine needs everywhere
  come from Nix; a project's own `mise.toml` pins the ones it builds with, and
  mise puts them first inside that project
  ([ADR 0008](docs/adr/0008-runtimes-and-path.md)).
- **App state stays mutable.** Settings and sessions that apps own are rebuilt
  by hand, never snapshotted
  ([ADR 0013](docs/adr/0013-app-state.md)).

## Adding something

| To add             | Put it in                                                                         |
| ------------------ | --------------------------------------------------------------------------------- |
| A CLI or TUI tool  | `modules/home/packages.nix`, from nixpkgs                                         |
| A GUI app          | `homebrew.casks` in `modules/darwin/homebrew.nix`                                 |
| An App Store app   | `homebrew.masApps` in the same file                                               |
| A font             | `fonts.packages` in `modules/darwin/fonts.nix`                                    |
| A macOS preference | One of the three defaults files; [AGENTS.md](AGENTS.md#rules) says which (rule 4) |

Then run `mac diff` and `mac apply`. The full table, including agents,
linters and pinned binaries, is in [AGENTS.md](AGENTS.md#adding-things).

## A new Mac

1. Install the Xcode Command Line Tools and Determinate Nix, and sign in to the
   App Store.
2. Clone and switch:

   ```sh
   git clone https://github.com/ranokay/dotfiles.git ~/dotfiles
   cd ~/dotfiles
   sudo nix run .#darwin-rebuild -- switch --flake .#mac
   ```

3. `mac restore` walks the rest of the runbook, and `mac manual` prints what
   only you can do.

The [restore runbook](docs/runbook.md) has every step, from a wiped disk to a
verified machine.

## Where things live

```text
flake.nix          inputs and the one host
hosts/mac/         the host: user, package set, Home Manager wiring
modules/darwin/    system: Homebrew, fonts, defaults, Spotlight
modules/home/      user: shell, git, SSH, packages, agents, the mac command
mise-tasks/mac/    one file per mac command
packages/          pinned releases: mise, Periphery Pro, macbar, Thymer
checks/, tests/    the flake checks and their fixtures
docs/              decisions, runbook, manual checklist
```

## Docs

- [Architecture decisions](docs/adr/): why each choice was made, and what was
  rejected.
- [Restore runbook](docs/runbook.md): from a wiped disk to a working Mac.
- [Manual checklist](docs/manual.md): what only a human can do.
- [Upstream workarounds](docs/workarounds.md): code that exists because of an
  upstream project, and when to remove it.
- [AGENTS.md](AGENTS.md): the contract for agents and contributors.

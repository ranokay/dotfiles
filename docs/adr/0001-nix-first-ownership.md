# Nix-first ownership boundaries

Status: Accepted

## Context

The pre-Nix machine had Homebrew, per-tool install scripts and global mise
packages all writing tools, PATH entries and configuration. Two owners for one
artifact produced silent shadowing and drift that no diff could explain. This
is one Mac for one user, with agentic work as the main workload.

## Decision

Every artifact has exactly one owner: nixpkgs through Home Manager for CLI and
TUI tools, the `llm-agents` input for agent CLIs, a pinned upstream release
binary in `packages/` for a CLI nixpkgs cannot keep current
([ADR 0016](0016-pinned-release-binaries.md)), a Homebrew cask for GUI apps
with no Nix package, and a human for App Store apps, licences and TCC grants.
System fonts come from nixpkgs through nix-darwin `fonts.packages`, never from
a cask. Homebrew runs casks only; the pinned launcher is on PATH, but
Homebrew's own bin directory is not, so an installed formula cannot shadow a
Nix package. No installer edits a shell rc file; PATH comes from Home Manager
only. Exceptions live in `docs/manual.md`.

## Alternatives considered

- **Homebrew formulae for CLI tools.** Duplicates nixpkgs and hides ownership
  behind a second updater; the cutover removes the old formulae.
- **`brew bundle dump` to import the old state.** Imports the mess this
  decision removes.
- **Installers that append to `~/.zshrc` or `~/.zshenv`.** A second PATH
  writer; an installer that does it is a bug.
- **Allow two owners when convenient.** That is the shadowing and drift this
  record exists to prevent.

## Consequences

Built: `AGENTS.md` rules 1–3, `modules/home/packages.nix`,
`modules/darwin/homebrew.nix`, the doctor drift checks and the manual
exceptions list. Agent-specific ownership is [ADR 0002](0002-agent-configuration-ownership.md).
Manual exceptions such as Ardia, Cua and Kiri remain until a deterministic
Darwin package exists; `mac doctor` reports loose binaries.

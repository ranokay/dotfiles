# Agent configuration has one writer

Status: Accepted

## Context

Claude Code, Codex and OpenCode each keep settings, sessions and project state,
and each ships an installer or self-updater. Letting those installers own
binaries and configuration puts a second writer on PATH and in dotfiles.
Owning whole config files from Nix would clobber state the apps need.

## Decision

Binaries come from the daily `llm-agents` input with no `nixpkgs` `follows`, so
an agent bump cannot move nixpkgs. Configuration uses Home Manager's native
modules with `mutableSettings`: declared keys are merged in, and app-owned
state such as `~/.claude.json` is left alone. MCP servers are declared once in
`programs.mcp` and reach each CLI through `enableMcpIntegration`. Factory hooks
and plugins will arrive later as a pinned Factory `homeModules.factory`.
Freshness comes from the daily CI update PR ([ADR 0005](0005-updates.md)), not
from a local activation job.

## Alternatives considered

- **Agents from nixpkgs.** Pins go stale against upstream releases, and an
  agent bump would drag nixpkgs with it.
- **Agents that self-update or use their own installers.** A second owner,
  PATH writes, and configuration outside the flake.
- **Home Manager owning the files whole.** Clobbers `~/.claude.json` and
  session state.
- **A hand-maintained MCP copy per CLI.** The three copies diverge.

## Consequences

Built: the `llm-agents` input without `follows`, the native modules in
`modules/home/agents/`, and `mutableSettings` for all three CLIs. The shared
MCP servers are in `modules/home/agents/mcp.nix`. Claude Code reads them
from a generated plugin, Codex from its merged `config.toml`, and OpenCode
from `home-manager.json`, which `OPENCODE_CONFIG` loads over its own file. A
secret stays in a private file outside the repository, which a wrapper reads
at launch. `mac doctor` warns when that file is missing or readable by others,
and when an agent's own config declares a shared server again.
The nightly launchd `agents-update` sync was removed by
[#5](https://github.com/ranokay/dotfiles/issues/5). The daily CI update PRs
were built by [#6](https://github.com/ranokay/dotfiles/issues/6). Not built:
Factory hooks and plugins as a Home Manager module, tracked in
[ranokay/factory#322](https://github.com/ranokay/factory/issues/322).

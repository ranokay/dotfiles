# Three agent CLIs, one source: the `llm-agents` flake input, which is rebuilt
# daily by CI update PRs ([ADR 0005](../../docs/adr/0005-updates.md)). nixpkgs
# never provides them, so a stale nixpkgs cannot pin an agent.
{ ... }:
{
  imports = [
    ./claude.nix
    ./codex.nix
    ./opencode.nix
  ];

  # Single declaration point for MCP servers. Each CLI below opts in, so a
  # server added here reaches all of them and nowhere else.
  programs.mcp.enable = true;
}

# Three agent CLIs, one source: the `llm-agents` flake input. nixpkgs never
# provides them, so a stale nixpkgs cannot pin an agent; the CI update PRs
# described in ADR 0005 will bump it, not a local job.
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

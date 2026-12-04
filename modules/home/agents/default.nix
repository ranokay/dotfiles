# Three agent CLIs and their hook binary, one source: the `llm-agents` flake
# input. nixpkgs never provides them, so a stale nixpkgs cannot pin an agent;
# the CI update PRs described in ADR 0005 will bump it, not a local job.
{ inputs, pkgs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;
in
{
  imports = [
    ./claude.nix
    ./codex.nix
    ./opencode.nix
  ];

  # `rtk` condenses command output for Claude Code's PreToolUse hook
  # (`rtk hook claude`). It comes from the same input as the CLIs and lands in
  # the profile that hook's PATH already contains.
  home.packages = [ inputs.llm-agents.packages.${system}.rtk ];

  # Single declaration point for MCP servers. Each CLI below opts in, so a
  # server added here reaches all of them and nowhere else.
  programs.mcp.enable = true;
}

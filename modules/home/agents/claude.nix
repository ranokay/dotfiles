{ inputs, pkgs, ... }:
let
  inherit (pkgs.stdenv.hostPlatform) system;
in
{
  programs.claude-code = {
    enable = true;
    package = inputs.llm-agents.packages.${system}.claude-code;

    # Merges the keys below into ~/.claude/settings.json and preserves
    # everything Claude Code writes itself. ~/.claude.json is never touched.
    mutableSettings = true;
    enableMcpIntegration = true;

    settings = {
      includeCoAuthoredBy = false;
      cleanupPeriodDays = 30;
    };
  };
}

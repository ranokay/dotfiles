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
      # Commits and PRs carry no Claude trailer, PR text or session link;
      # `false` turns off all three (Claude Code 2.1.281 or later).
      attribution = false;
      cleanupPeriodDays = 30;
    };
  };
}

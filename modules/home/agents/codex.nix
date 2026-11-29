{ inputs, pkgs, ... }:
let
  inherit (pkgs.stdenv.hostPlatform) system;
in
{
  programs.codex = {
    enable = true;
    package = inputs.llm-agents.packages.${system}.codex;

    # Merges declared keys into ~/.codex/config.toml; keys Codex or the user
    # add stay put. No settings are declared until the inventory lands.
    mutableSettings = true;
    enableMcpIntegration = true;

    settings = { };
  };
}

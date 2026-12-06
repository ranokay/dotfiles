{ inputs, pkgs, ... }:
let
  inherit (pkgs.stdenv.hostPlatform) system;
in
{
  programs.codex = {
    enable = true;
    package = inputs.llm-agents.packages.${system}.codex;

    # Merges declared keys into ~/.codex/config.toml; keys Codex or the user
    # add stay put. None are declared, so the file stays Codex's own.
    mutableSettings = true;
    enableMcpIntegration = true;

    settings = { };
  };
}

{ inputs, pkgs, ... }:
let
  inherit (pkgs.stdenv.hostPlatform) system;
in
{
  programs.opencode = {
    enable = true;
    package = inputs.llm-agents.packages.${system}.opencode;

    # No `settings` yet, so Home Manager writes no config file and the
    # existing ~/.config/opencode/opencode.json keeps working. Declaring
    # `settings` later hands ownership of that file to Home Manager.
    enableMcpIntegration = true;
  };
}

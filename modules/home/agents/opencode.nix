{ inputs, pkgs, ... }:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  opencode2 = inputs.llm-agents.packages.${system}.opencode2;
  # The wrapper keeps opencode2's version and meta, so `mac inventory` lists
  # it as the llm-agents package it is.
  opencode =
    pkgs.runCommand "opencode2-compat"
      {
        inherit (opencode2) version;
        meta = opencode2.meta // {
          mainProgram = "opencode";
        };
      }
      ''
        mkdir -p "$out/bin"
        ln -s ${opencode2}/bin/opencode2 "$out/bin/opencode"
        ln -s ${opencode2}/bin/opencode2 "$out/bin/opencode2"
      '';
in
{
  programs.opencode = {
    enable = true;
    package = opencode;

    # No `settings` yet, so Home Manager writes no config file and the
    # existing ~/.config/opencode/opencode.json keeps working. Declaring
    # `settings` later hands ownership of that file to Home Manager.
    enableMcpIntegration = true;
  };
}

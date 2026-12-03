# The `mac` CLI. The script sources live in `scripts/` so shellcheck sees
# them; here they are packaged with pinned runtime tools and the docs path
# baked in.
{ pkgs, ... }:
let
  common = with pkgs; [
    coreutils
    findutils
    git
    gnugrep
    gnused
    jq
  ];

  doctor = pkgs.writeShellApplication {
    name = "mac-doctor";
    runtimeInputs = common;
    text = builtins.readFile ../../scripts/doctor.sh;
  };

  mac = pkgs.writeShellApplication {
    name = "mac";
    runtimeInputs = common ++ [ doctor ];
    text = builtins.replaceStrings [ "@DOCS@" ] [ "${../../docs}" ] (
      builtins.readFile ../../scripts/mac.sh
    );
  };
in
{
  home.packages = [ mac ];
}

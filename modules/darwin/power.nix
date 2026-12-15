# Power settings run as root at the end of activation, from `vars.power`:
# pmset keeps one set per power source, so battery and adapter can differ,
# which nix-darwin's power options cannot express (WA-007).
# `mac doctor` reads the same values back. A failure warns and leaves the
# rest of activation alone; a Mac without a battery has no -b set to write.
{ lib, vars, ... }:
let
  pmsetArgs =
    source: lib.concatStringsSep " " (lib.mapAttrsToList (k: v: "${k} ${toString v}") source);
in
{
  system.activationScripts.postActivation.text = lib.mkAfter ''
    echo >&2 "power settings..."
    /usr/bin/pmset -b ${pmsetArgs vars.power.battery} || echo >&2 "warning: pmset -b failed (exit $?); mac doctor will report the drift"
    /usr/bin/pmset -c ${pmsetArgs vars.power.ac} || echo >&2 "warning: pmset -c failed (exit $?); mac doctor will report the drift"
  '';
}

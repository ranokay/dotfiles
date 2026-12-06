# Spotlight exclusions run as root at the end of activation, after Home
# Manager and before /run/current-system moves, and record what they measured
# in the status file from `vars.spotlightStatus` for `mac doctor`. The paths
# are data in vars, shared with the expectation `mac doctor` uses. Nix's bash
# runs it, the same bash the tests use; /bin/bash is 3.2.
{
  lib,
  pkgs,
  vars,
  ...
}:
{
  system.activationScripts.postActivation.text = lib.mkAfter ''
    echo >&2 "spotlight exclusions..."
    JQ=${pkgs.jq}/bin/jq ${pkgs.bash}/bin/bash ${./spotlight.sh} "$(readlink -f "$systemConfig")" ${lib.escapeShellArg vars.spotlightStatus} ${lib.escapeShellArgs vars.spotlightPaths} || echo >&2 "warning: spotlight exclusions failed (exit $?); mac doctor will report a missing or stale status"
  '';
}

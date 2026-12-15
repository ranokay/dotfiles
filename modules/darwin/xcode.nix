# Xcode, when the hand-installed app is present (`vars.xcode`): activation
# selects it over the Command Line Tools and runs its first launch, which
# installs the system components and accepts the license, so Xcode never
# prompts on first open or after an update. Both run as root at the end of
# activation and only when needed; a failure warns, and `mac doctor` reports
# what is still missing. Simulator platforms stay manual (8 GB each).
# nix-darwin has no Xcode option (WA-008).
{ lib, vars, ... }:
let
  developer = "${vars.xcode}/Contents/Developer";
in
{
  assertions = [
    {
      assertion = lib.hasPrefix "/" vars.xcode && lib.hasSuffix ".app" vars.xcode;
      message = "vars.xcode must be an absolute path to an .app bundle, not ${vars.xcode}";
    }
  ];

  system.activationScripts.postActivation.text = lib.mkAfter ''
    if [ -d ${lib.escapeShellArg developer} ]; then
      xcode_selected=$(/usr/bin/xcode-select -p 2>/dev/null || true)
      if [ "''${xcode_selected%/}" != ${lib.escapeShellArg developer} ]; then
        echo >&2 "selecting Xcode..."
        /usr/bin/xcode-select -s ${lib.escapeShellArg developer} ||
          echo >&2 "warning: xcode-select failed (exit $?); mac doctor will report it"
      fi
      if ! ${lib.escapeShellArg "${developer}/usr/bin/xcodebuild"} -checkFirstLaunchStatus >/dev/null 2>&1; then
        echo >&2 "installing Xcode's system components..."
        ${lib.escapeShellArg "${developer}/usr/bin/xcodebuild"} -runFirstLaunch ||
          echo >&2 "warning: xcodebuild -runFirstLaunch failed (exit $?); mac doctor will report it"
      fi
    fi
  '';
}

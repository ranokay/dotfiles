# How a declared preference becomes `defaults` writes. The expectations doctor
# reads and the inventory the Map reads both convert through here, so the two
# never disagree on a domain or a value.
{
  lib,
  inputs,
  home,
}:
let
  inherit (lib)
    concatMap
    isAttrs
    isBool
    isFloat
    isInt
    isList
    isString
    ;

  # How `defaults read` prints a value: booleans as 1/0, numbers and strings
  # as-is; a `~` path stays literal because that is what the plist holds.
  show =
    path: value:
    if isBool value then
      (if value then "1" else "0")
    else if isInt value || isFloat value then
      toString value
    else if isString value then
      value
    else
      throw "mac: cannot compare ${path} (${builtins.typeOf value}) with defaults; extend modules/home/mac/defaults-lib.nix";

  systemDomain =
    domain: if lib.hasPrefix "/" domain then domain else "/Library/Preferences/${domain}";

  userDomain =
    domain:
    if lib.hasPrefix "/" domain then
      domain
    else if lib.hasPrefix "~/" domain then
      "${home}/${lib.removePrefix "~/" domain}"
    else
      domain;

  plistLib = import "${inputs.nix-plist-manager}/lib/settings" { inherit lib; };
in
{
  inherit
    show
    systemDomain
    userDomain
    plistLib
    ;

  plistTree = import "${inputs.nix-plist-manager}/lib/options.nix" { inherit lib; };

  # nix-darwin writes these `system.defaults` scopes to these plist domains
  # (modules/system/defaults-write.nix in nix-darwin). `area` is the group the
  # Map files a scope's settings under.
  scopeTargets = {
    NSGlobalDomain = {
      domain = "NSGlobalDomain";
      area = "Global";
    };
    menuExtraClock = {
      domain = "com.apple.menuextra.clock";
      area = "Menu Bar";
    };
    desktopservices = {
      domain = "com.apple.desktopservices";
      area = "Finder";
    };
    dock = {
      domain = "com.apple.dock";
      area = "Dock";
    };
    finder = {
      domain = "com.apple.finder";
      area = "Finder";
    };
    trackpad = {
      domain = "com.apple.AppleMultitouchTrackpad";
      area = "Trackpad";
    };
    screencapture = {
      domain = "com.apple.screencapture";
      area = "Screenshots";
    };
    screensaver = {
      domain = "com.apple.screensaver";
      area = "Lock Screen";
    };
    WindowManager = {
      domain = "com.apple.WindowManager";
      area = "Desktop & Dock";
    };
    controlcenter = {
      domain = "com.apple.controlcenter";
      area = "Control Center";
      byHost = true;
    };
    loginwindow = {
      domain = "/Library/Preferences/com.apple.loginwindow";
      area = "Users & Groups";
    };
    SoftwareUpdate = {
      domain = "/Library/Preferences/com.apple.SoftwareUpdate";
      area = "General";
    };
  };

  # The scalar writes among nix-plist-manager plan steps, in the form
  # activation leaves them. Only scalar writes are comparable as
  # `defaults read` text; composite values are skipped rather than compared
  # wrongly.
  planWrites =
    scope: steps:
    concatMap (
      step:
      if step.op == "write" && !(isAttrs step.value) && !(isList step.value) then
        [
          {
            domain = if scope == "system" then systemDomain step.key.domain else userDomain step.key.domain;
            key = step.key.name;
            value = show "nix-plist-manager.${scope}.${step.key.domain}.${step.key.name}" step.value;
            byHost = step.key.byHost or false;
          }
        ]
      else
        [ ]
    ) steps;
}

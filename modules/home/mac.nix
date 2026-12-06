# The `mac` command surface. Subcommand scripts live in `mise-tasks/mac/` so
# shellcheck sees them; Home Manager links them into mise's global task
# directory, and the repo copy wins inside ~/dotfiles. The same module writes
# the expectations `mac doctor` and `mac clean` read, computed from the
# evaluated configuration: no expected value is copied here.
{
  config,
  lib,
  pkgs,
  inputs,
  osConfig,
  vars,
  ...
}:
let
  inherit (lib)
    concatLists
    concatMap
    filterAttrs
    isAttrs
    isBool
    isFloat
    isInt
    isString
    mapAttrsToList
    nameValuePair
    unique
    ;

  home = config.home.homeDirectory;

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
      throw "mac: cannot compare ${path} (${builtins.typeOf value}) with defaults; extend modules/home/mac.nix";

  # nix-darwin writes these `system.defaults` scopes to these plist domains
  # (modules/system/defaults-write.nix in nix-darwin). The values come from
  # the evaluated system config.
  scopeTargets = {
    NSGlobalDomain = {
      domain = "NSGlobalDomain";
    };
    menuExtraClock = {
      domain = "com.apple.menuextra.clock";
    };
    desktopservices = {
      domain = "com.apple.desktopservices";
    };
    dock = {
      domain = "com.apple.dock";
    };
    finder = {
      domain = "com.apple.finder";
    };
    trackpad = {
      domain = "com.apple.AppleMultitouchTrackpad";
    };
    screencapture = {
      domain = "com.apple.screencapture";
    };
    screensaver = {
      domain = "com.apple.screensaver";
    };
    WindowManager = {
      domain = "com.apple.WindowManager";
    };
    controlcenter = {
      domain = "com.apple.controlcenter";
      byHost = true;
    };
    loginwindow = {
      domain = "/Library/Preferences/com.apple.loginwindow";
    };
    SoftwareUpdate = {
      domain = "/Library/Preferences/com.apple.SoftwareUpdate";
    };
  };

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

  scopeEntries =
    scope:
    let
      target = scopeTargets.${scope};
      # The deprecated dock alias is not a written preference.
      values = builtins.removeAttrs (osConfig.system.defaults.${scope} or { }) [ "expose-group-by-app" ];
    in
    mapAttrsToList (key: value: {
      inherit (target) domain;
      inherit key;
      value = show "system.defaults.${scope}.${key}" value;
      byHost = target.byHost or false;
    }) (filterAttrs (_: value: value != null) values);

  customEntries =
    prefix: values: domainFor:
    concatLists (
      mapAttrsToList (
        domain: keys:
        mapAttrsToList (key: value: {
          domain = domainFor domain;
          inherit key;
          value = show "${prefix}.${domain}.${key}" value;
          byHost = false;
        }) (filterAttrs (_: value: value != null) keys)
      ) values
    );

  plistLib = import "${inputs.nix-plist-manager}/lib/settings" { inherit lib; };
  plistTree = import "${inputs.nix-plist-manager}/lib/options.nix" { inherit lib; };

  # nix-plist-manager exposes the evaluated settings as plan steps, so the
  # expectations follow the same conversion activation uses. Only scalar
  # writes are comparable as `defaults read` text; composite values are
  # skipped rather than compared wrongly.
  plistEntries =
    scope: values: ignoreWarnings:
    let
      inherit
        (plistLib.module.build {
          tree = plistTree;
          inherit
            ignoreWarnings
            scope
            values
            ;
        })
        plan
        ;
      scalar = step: step.op == "write" && !(isAttrs step.value) && !(builtins.isList step.value);
    in
    concatMap (
      step:
      if scalar step then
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
    ) plan;

  defaults = unique (concatLists [
    (concatMap scopeEntries (builtins.attrNames scopeTargets))
    (customEntries "system.defaults.CustomSystemPreferences"
      osConfig.system.defaults.CustomSystemPreferences
      systemDomain
    )
    (customEntries "system.defaults.CustomUserPreferences"
      (osConfig.system.defaults.CustomUserPreferences or { })
      userDomain
    )
    (plistEntries "system" osConfig.programs.nix-plist-manager.options
      osConfig.programs.nix-plist-manager.ignoreWarnings
    )
    (plistEntries "user" config.programs.nix-plist-manager.options
      config.programs.nix-plist-manager.ignoreWarnings
    )
  ]);

  launchdLabel = name: agent: agent.serviceConfig.Label or agent.config.Label or name;
  declaredLaunchd =
    mapAttrsToList launchdLabel osConfig.launchd.daemons
    ++ mapAttrsToList launchdLabel osConfig.launchd.user.agents
    ++ mapAttrsToList launchdLabel config.launchd.agents;

  manualLaunchd = import ./launchd-exceptions.nix;
  manualBinarySet = import ./manual-binaries.nix;

  # nix-homebrew keeps the taps-env store path inside the script activation
  # runs rather than in an option. The expectations carry that script's path
  # so doctor reads the Taps link target from the generation itself instead
  # of re-deriving (and duplicating) nix-homebrew's derivation. The line must
  # be exactly the script: an empty or embedded answer would let doctor call
  # any link ok, so evaluation fails instead.
  setupScript =
    let
      text = osConfig.system.activationScripts."setup-homebrew".text;
      found = builtins.filter (match: match != null) (
        map (line: builtins.match "(/nix/store/[a-z0-9]+-setup-homebrew)" line) (lib.splitString "\n" text)
      );
    in
    if builtins.length found != 1 then
      throw "mac: setup-homebrew.text names ${toString (builtins.length found)} setup scripts on a line of their own, want one; extend modules/home/mac.nix"
    else
      builtins.head (builtins.head found);

  # `mac doctor` compares the running Determinate Nix with the release CI
  # installs. Parse check.yml's pinned action comment instead of copying the
  # version here: a workflow bump moves the expectation with it.
  determinateVersion =
    let
      pattern = ".*DeterminateSystems/determinate-nix-action@[0-9a-f]{40} # v([0-9]+\\.[0-9]+\\.[0-9]+).*";
      matches = builtins.filter (match: match != null) (
        map (line: builtins.match pattern line) (
          lib.splitString "\n" (builtins.readFile ../../.github/workflows/check.yml)
        )
      );
    in
    if matches == [ ] then
      throw "mac: check.yml has no pinned determinate-nix-action with a # vX.Y.Z comment"
    else
      builtins.head (builtins.head matches);

  expected = {
    version = 1;
    inherit defaults;
    nix = {
      # The version check.yml installs; see determinateVersion above.
      inherit determinateVersion;
    };
    # nix-homebrew exposes each cask as an attrset with its name.
    casks = map (cask: if builtins.isAttrs cask then cask.name else cask) osConfig.homebrew.casks;
    homebrew = {
      # The next activation's cleanup mode, so `mac diff` can say whether a
      # removal zaps data (ADR 0007).
      inherit (osConfig.homebrew.onActivation) cleanup;
      # App Store ids by display name; `mac diff` compares them with `mas list`.
      inherit (osConfig.homebrew) masApps;
      # The setup script the activated generation runs (see setupScript
      # above); doctor reads the pinned tap target out of it.
      inherit setupScript;
    };
    firewall = {
      enable = osConfig.networking.applicationFirewall.enable;
      stealth = osConfig.networking.applicationFirewall.enableStealthMode;
      signed = osConfig.networking.applicationFirewall.allowSigned;
    };
    path = {
      # The two tails Home Manager appends after the Nix profile, plus the Nix
      # profiles themselves; /etc/paths covers the OS directories at runtime.
      allowed = [
        "${home}/.local/bin"
        "${home}/.kiri/bin"
        "${home}/.nix-profile/bin"
        "${config.home.profileDirectory}/bin"
        "/run/current-system/sw/bin"
        "/nix/var/nix/profiles/default/bin"
      ];
      # Directories a task shell may inherit from Nix itself. They are data so
      # doctor has no directory policy of its own.
      nixDirs = [
        "/run/current-system/sw/bin"
        "${config.home.profileDirectory}/bin"
        "/nix/var/nix/profiles/default/bin"
        "${home}/.nix-profile/bin"
      ];
      nixPrefixes = [
        "/nix/store/"
        "/nix/var/nix/profiles/"
        "/etc/profiles/"
        "/run/current-system/"
      ];
    };
    launchd =
      map (label: {
        inherit label;
        reason = "declared in the flake";
      }) (unique declaredLaunchd)
      ++ mapAttrsToList (label: reason: { inherit label reason; }) manualLaunchd;
    manualBinaries = builtins.attrNames manualBinarySet;
    # Budgets from the issue, with the generation window from ADR 0015: an
    # interactive shell under 150 ms, and no more than 30 generations while
    # clean keeps the newest 10 and 30 days. The numbers live here, not in
    # the shell.
    budgets = {
      zshStartupMs = 150;
      maxGenerations = 30;
      keepGenerations = 10;
      generationAgeDays = 30;
      installerAgeDays = 30;
    };
    # The store is immutable and huge, and the source tree is churn; indexing
    # either buys Spotlight nothing. The activation step reads the same list
    # and writes the measured result to the same status path.
    spotlight = vars.spotlightPaths;
    inherit (vars) spotlightStatus;
    # Doctor checks the signing agent holds this key and the token's Keychain
    # item exists; it never reads the token.
    signing = {
      inherit (vars.signing) publicKey keychainItem;
      socket = "${config.home.homeDirectory}/.ssh/agent/signing.sock";
    };
  };

  taskDir = ../../mise-tasks/mac;
  taskLinks = lib.mapAttrs' (
    name: _:
    nameValuePair ".config/mise/tasks/mac/${name}" {
      source = taskDir + "/${name}";
    }
  ) (builtins.readDir taskDir);
in
{
  home.file = taskLinks // {
    ".config/mac/expected.json".text = builtins.toJSON expected;
  };

  # A program, not a second implementation (ADR 0010): it forwards to the
  # mise tasks and generates help from their headers; the zsh completion asks
  # the program for the same lists.
  home.packages = [
    (pkgs.symlinkJoin {
      name = "mac";
      paths = [
        (pkgs.writeShellApplication {
          name = "mac";
          text = builtins.readFile ./mac-cli.sh;
        })
        (pkgs.writeTextDir "share/zsh/site-functions/_mac" (builtins.readFile ./mac-completion.zsh))
      ];
    })
  ];
}

# The Map's data (ADR 0020): everything the configuration declares, written
# to ~/.config/mac/inventory.json and printed by `mac inventory`. Every field
# comes from the evaluated configuration, the module system or the pinned
# taps, so nothing here is a second copy of a declaration.
{
  config,
  options,
  osConfig,
  osOptions,
  lib,
  pkgs,
  inputs,
  vars,
  ...
}:
let
  inherit (lib)
    attrByPath
    concatLists
    concatMap
    concatStringsSep
    elem
    filter
    hasPrefix
    hasSuffix
    head
    last
    mapAttrsToList
    optional
    removePrefix
    showOption
    splitString
    ;

  whyLib = import ../../../lib/why.nix { inherit lib; };
  caskLib = import ../../../lib/cask-membership.nix { inherit lib; };
  inherit
    (import ./defaults-lib.nix {
      inherit lib inputs;
      home = config.home.homeDirectory;
    })
    show
    systemDomain
    userDomain
    scopeTargets
    plistLib
    plistTree
    planWrites
    ;

  # Store paths never reach the file: a declaration in this repository is
  # named by its repo-relative path, one in an input's module by that input.
  root = toString ../../.. + "/";
  inputRoots = mapAttrsToList (name: input: {
    inherit name;
    prefix = "${input}/";
  }) (removeAttrs inputs [ "self" ]);
  inputOf =
    path:
    let
      found = filter (input: hasPrefix input.prefix path) inputRoots;
    in
    if found == [ ] then null else (head found).name;
  # A directory module is its default.nix, the file an editor can open.
  sourceFile =
    path:
    let
      file = toString path;
    in
    if builtins.pathExists "${file}/default.nix" then "${file}/default.nix" else file;
  located =
    path:
    let
      file = sourceFile path;
    in
    if hasPrefix root file then
      {
        file = removePrefix root file;
        via = null;
      }
    else
      {
        file = null;
        via = inputOf file;
      };
  # The first definition in this repository wins over one in an input.
  declaredIn =
    defs:
    let
      ours = filter (def: hasPrefix root (toString def.file)) defs;
    in
    if defs == [ ] then
      {
        file = null;
        via = null;
      }
    else
      located (head (ours ++ defs)).file;

  # The 1-based line of the first line in `text` holding any of `needles`.
  lineOf =
    text: needles:
    let
      index = lib.lists.findFirstIndex (line: lib.any (needle: lib.hasInfix needle line) needles) null (
        splitString "\n" text
      );
    in
    if index == null then null else index + 1;

  # A package's owner (ADR 0001) is where its expression lives: a pinned
  # release in packages/, a program built here, or the input that holds it.
  sourceOf =
    pkg:
    let
      position = pkg.meta.position or null;
    in
    if position == null then
      "unknown"
    else if hasPrefix "${root}packages/" position then
      "release"
    else if hasPrefix root position then
      "dotfiles"
    else
      let
        input = inputOf position;
      in
      if input == null then "unknown" else input;
  versionOf =
    pkg:
    let
      version = pkg.version or (lib.getVersion pkg);
    in
    if version == "" then null else version;

  item =
    fields:
    {
      title = null;
      id = null;
      version = null;
      description = null;
      line = null;
    }
    // fields;

  # A list option resolves `mkIf`, `mkMerge` and priorities per element, and
  # a definition still holds them, so they are resolved here the same way.
  resolve =
    value:
    let
      type = value._type or null;
    in
    if type == "if" then
      (if value.condition then resolve value.content else [ ])
    else if type == "merge" then
      concatMap resolve value.contents
    else if type == "override" || type == "order" then
      resolve value.content
    else
      [ value ];
  packagesIn = values: filter lib.isDerivation (concatMap resolve values);
  # The names an attribute-set definition declares, through the same wrappers.
  namesIn = value: concatMap builtins.attrNames (filter builtins.isAttrs (resolve value));

  packageItems =
    kind: scope: option:
    concatMap (
      def:
      map (
        pkg:
        item (
          {
            name = lib.getName pkg;
            inherit kind scope;
            source = sourceOf pkg;
            version = versionOf pkg;
            description = pkg.meta.description or null;
          }
          // located def.file
        )
      ) (packagesIn def.value)
    ) option.definitionsWithLocations;

  # A cask's display name, description and version, read from its file in the
  # pinned tap; a cask whose version is :latest has none.
  tapFiles = lib.mapAttrs (_: caskLib.filesAt) osConfig.nix-homebrew.taps;
  caskFields =
    file:
    let
      lines = splitString "\n" (builtins.readFile file);
      first =
        pattern:
        let
          found = filter (match: match != null) (map (builtins.match pattern) lines);
        in
        if found == [ ] then null else head (head found);
    in
    {
      title = first "[[:space:]]*name \"([^\"]*)\".*";
      description = first "[[:space:]]*desc \"(.*)\"[[:space:]]*";
      version = first "[[:space:]]*version \"([^\"]*)\".*";
    };
  caskItems = concatMap (
    def:
    let
      text = builtins.readFile (sourceFile def.file);
    in
    map (
      cask:
      let
        token = if builtins.isAttrs cask then cask.name else cask;
        file = caskLib.fileFor tapFiles token;
      in
      item (
        {
          name = token;
          kind = "app";
          source = "cask";
          scope = "system";
          line = lineOf text [ "\"${token}\"" ];
        }
        // lib.optionalAttrs (file != null) (caskFields file)
        // located def.file
      )
    ) def.value
  ) osOptions.homebrew.casks.definitionsWithLocations;

  masItems = concatMap (
    def:
    let
      text = builtins.readFile (sourceFile def.file);
    in
    mapAttrsToList (
      name: id:
      item (
        {
          inherit name id;
          kind = "app";
          source = "app-store";
          scope = "system";
          line = lineOf text [
            "\"${name}\" ="
            "${name} ="
          ];
        }
        // located def.file
      )
    ) def.value
  ) osOptions.homebrew.masApps.definitionsWithLocations;

  manualFile = ./manual-binaries.nix;
  manualText = builtins.readFile manualFile;
  manualItems = mapAttrsToList (
    name: description:
    item (
      {
        inherit name description;
        kind = "binary";
        source = "manual";
        scope = "user";
        line = lineOf manualText [
          "\"${name}\" ="
          "  ${name} ="
        ];
      }
      // located manualFile
    )
  ) (import manualFile);

  manualAppFile = ./manual-apps.nix;
  manualAppText = builtins.readFile manualAppFile;
  manualAppItems = mapAttrsToList (
    name: description:
    item (
      {
        inherit name description;
        kind = "app";
        source = "manual";
        scope = "user";
        line = lineOf manualAppText [
          "\"${name}\" ="
          "  ${name} ="
        ];
      }
      // located manualAppFile
    )
  ) (import manualAppFile);

  # Plumbing an input's module adds for itself, which this configuration
  # never chose: the module's own tools (nix-darwin's darwin-rebuild, Home
  # Manager's session variables), shell completions, the -interactive builds
  # of the default shells, and packages with no source position at all.
  plumbing =
    it:
    it.source == "unknown"
    || (
      it.via or null != null
      && (it.source == it.via || hasSuffix "-completions" it.name || hasSuffix "-interactive" it.name)
    );

  apps = filter (it: !plumbing it) (concatLists [
    caskItems
    masItems
    (packageItems "package" "user" options.home.packages)
    (packageItems "package" "system" osOptions.environment.systemPackages)
    (packageItems "font" "system" osOptions.fonts.packages)
    manualItems
    manualAppItems
  ]);

  # Settings come from the three defaults files (AGENTS.md rule 4), read as
  # written: the evaluated config has the values, but only the source
  # attribute sets know where each was declared and what comment sits above.
  # Imported outside the module system, those files take no arguments but
  # lib, pkgs, inputs and vars; one that needs config fails here by name.
  declarations = [
    {
      path = ../../darwin/defaults/system.nix;
      cfg = osConfig;
      scope = "system";
    }
    {
      path = ../../darwin/defaults/plist.nix;
      cfg = osConfig;
      scope = "system";
    }
    {
      path = ../defaults.nix;
      cfg = config;
      scope = "user";
    }
  ];

  # Every declaration under `set`, with its position and then the position of
  # each enclosing attribute, innermost first.
  walk =
    isLeaf: prefix: set: enclosing:
    concatLists (
      mapAttrsToList (
        name: value:
        let
          path = prefix ++ [ name ];
          positions = [ (builtins.unsafeGetAttrPos name set) ] ++ enclosing;
        in
        if isLeaf path then
          [ { inherit path positions; } ]
        else if builtins.isAttrs value then
          walk isLeaf path value positions
        else
          throw "mac inventory: ${showOption path} is not a setting; extend modules/home/mac/inventory.nix"
      ) set
    );

  customScopes = [
    "CustomSystemPreferences"
    "CustomUserPreferences"
  ];

  optionDescription =
    option:
    let
      text = option.description or null;
      plain = if builtins.isString text then text else text.text or null;
    in
    if plain == null || lib.trim plain == "" then null else lib.trim plain;

  setting =
    decl: leaf: fields:
    {
      option = showOption leaf.path;
      inherit (decl) scope file;
      # A generated attribute has no position; the set holding it has one.
      line = (lib.findFirst (pos: pos != null) null leaf.positions).line or null;
      why = whyLib.nearest decl.text leaf.positions;
      # As written: nix-darwin maps some values (Finder's "Home" becomes
      # "PfHm"), and the writes below carry the mapped form.
      value =
        let
          written = attrByPath leaf.path null decl.raw;
        in
        if builtins.isAttrs written then attrByPath leaf.path null decl.cfg else written;
    }
    // fields;

  typedSetting =
    decl: leaf:
    let
      scope = builtins.elemAt leaf.path 2;
      key = last leaf.path;
      custom = elem scope customScopes;
      target =
        scopeTargets.${scope}
          or (throw "mac inventory: no plist domain for system.defaults.${scope}; add it to scopeTargets in modules/home/mac/defaults-lib.nix");
      domain =
        if !custom then
          target.domain
        else if scope == "CustomSystemPreferences" then
          systemDomain (builtins.elemAt leaf.path 3)
        else
          userDomain (builtins.elemAt leaf.path 3);
      value = attrByPath leaf.path null decl.cfg;
    in
    setting decl leaf {
      area = if custom then builtins.elemAt leaf.path 3 else target.area;
      label = key;
      description = if custom then null else optionDescription (attrByPath leaf.path null osOptions);
      writes = optional (value != null) {
        inherit domain key;
        value = show (showOption leaf.path) value;
        byHost = if custom then false else target.byHost or false;
      };
    };

  firewallSetting =
    decl: leaf:
    setting decl leaf {
      area = "Firewall";
      label = last leaf.path;
      description = optionDescription (attrByPath leaf.path null osOptions);
      # The socketfilterfw tool applies these; doctor reads them back itself.
      writes = [ ];
    };

  plistPrefix = [
    "programs"
    "nix-plist-manager"
    "options"
  ];
  plistSetting =
    decl: leaf:
    let
      entry = attrByPath (lib.drop (builtins.length plistPrefix) leaf.path) null plistTree;
      ui = if entry.ui != [ ] && head entry.ui == "System Settings" then lib.tail entry.ui else entry.ui;
      value = attrByPath leaf.path null decl.cfg;
    in
    setting decl leaf {
      area = if ui == [ ] then "System Settings" else head ui;
      label = concatStringsSep " › " (if lib.length ui > 1 then lib.tail ui else ui);
      description = if entry.description == "" then null else entry.description;
      # nix-plist-manager applies a setting only in its own scope.
      writes =
        if value == null || entry.scope != decl.scope then
          [ ]
        else
          planWrites decl.scope (entry.plan value);
    };

  settingsOf =
    declaration:
    let
      raw = import declaration.path {
        inherit
          lib
          pkgs
          inputs
          vars
          ;
      };
      decl = declaration // {
        inherit raw;
        text = builtins.readFile declaration.path;
        inherit (located declaration.path) file;
      };
      under = path: attrByPath path { } raw;
      typed = [
        "system"
        "defaults"
      ];
      firewall = [
        "networking"
        "applicationFirewall"
      ];
      depth = path: builtins.length path;
    in
    map (typedSetting decl) (
      walk (
        path: depth path == (if elem (builtins.elemAt path 2) customScopes then 5 else 4)
      ) typed (under typed) [ ]
    )
    ++ map (firewallSetting decl) (walk (path: depth path == 3) firewall (under firewall) [ ])
    ++ map (plistSetting decl) (
      walk (
        path: plistLib.isSetting (attrByPath (lib.drop (builtins.length plistPrefix) path) null plistTree)
      ) plistPrefix (under plistPrefix) [ ]
    );

  settings = concatMap settingsOf declarations;

  # Agents are the enabled programs that take MCP servers. The option tree is
  # searched, not config: a removed program's config throws when read.
  # Only a program this configuration enables is read: reading a renamed
  # program's alias would print its deprecation warning.
  agentNames = builtins.attrNames (
    lib.filterAttrs (
      name: program:
      program ? enableMcpIntegration && program.enable.isDefined && config.programs.${name}.enable
    ) options.programs
  );
  agents = map (
    name:
    let
      program = config.programs.${name};
      pkg = program.package or null;
    in
    {
      inherit name;
      version = if pkg == null then null else versionOf pkg;
      source = if pkg == null then "unknown" else sourceOf pkg;
      description = if pkg == null then null else pkg.meta.description or null;
      mcp = program.enableMcpIntegration;
      line = null;
    }
    // declaredIn options.programs.${name}.enable.definitionsWithLocations
  ) agentNames;

  # The single declaration point for MCP servers (modules/home/agents). Only
  # the transport is listed: a server's env and headers may hold secrets.
  mcpServers = mapAttrsToList (
    name: server:
    {
      inherit name;
      transport = if (server.url or null) != null then "http" else "stdio";
      agents = filter (agent: config.programs.${agent}.enableMcpIntegration) agentNames;
      line = null;
    }
    // declaredIn (
      filter (def: elem name (namesIn def.value)) options.programs.mcp.servers.definitionsWithLocations
    )
  ) config.programs.mcp.servers;

  labelOf = name: job: job.serviceConfig.Label or job.config.Label or name;
  declaredJobs =
    scope: option: jobs:
    concatMap (
      def:
      concatMap (
        name:
        optional (jobs ? ${name}) (
          {
            label = labelOf name jobs.${name};
            inherit scope;
            declared = true;
            reason = null;
            line = null;
          }
          // located def.file
        )
      ) (lib.unique (namesIn def.value))
    ) option.definitionsWithLocations;
  exceptionsFile = ./launchd-exceptions.nix;
  exceptionsText = builtins.readFile exceptionsFile;
  services =
    declaredJobs "system" osOptions.launchd.daemons osConfig.launchd.daemons
    ++ declaredJobs "user" osOptions.launchd.user.agents osConfig.launchd.user.agents
    ++ declaredJobs "user" options.launchd.agents config.launchd.agents
    ++ mapAttrsToList (
      label: reason:
      {
        inherit label reason;
        scope = null;
        declared = false;
        line = lineOf exceptionsText [ "\"${label}\" =" ];
      }
      // located exceptionsFile
    ) (import exceptionsFile);

  inventory = {
    version = 1;
    apps = lib.unique apps;
    inherit
      settings
      agents
      mcpServers
      services
      ;
  };
in
{
  # The file names no store path, so it carries no store references; the
  # check in checks/default.nix holds it to that.
  home.file.".config/mac/inventory.json".text = builtins.unsafeDiscardStringContext (
    builtins.toJSON inventory
  );
}

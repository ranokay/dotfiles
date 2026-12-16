# The flake checks (ADR 0011). A script check copies only the files it names
# into its source, so an edit reruns just the checks that read that file; an
# eval check compares tests/<name>/expr.nix with expected.nix while the flake
# evaluates. Only `formatting` reads the whole tree, and `closure` builds the
# system.
{
  pkgs,
  self,
  mac,
  hm,
  expected,
  inventory,
  treefmt,
  lintTools,
}:
let
  inherit (pkgs) lib;
  fs = lib.fileset;

  # Runs `script` in a copy of `files` (paths in this repository), with bash
  # and `tools` on PATH and `env` as extra environment. NO_COLOR keeps every
  # fixture's output plain; a check that tests color unsets it.
  check =
    name:
    {
      files,
      tools ? [ ],
      env ? { },
      script ? "bash tests/${name}.sh",
    }:
    let
      src = fs.toSource {
        root = ../.;
        fileset = fs.unions files;
      };
    in
    pkgs.runCommandLocal "check-${name}"
      ({ NO_COLOR = "1"; } // env // { nativeBuildInputs = [ pkgs.bash ] ++ tools; })
      ''
        export HOME=$TMPDIR
        cd ${src}
        ${script}
        touch $out
      '';

  # tests/<name>.sh plus the files it reads.
  shellTest =
    name: args:
    check name (
      args
      // {
        files = [ (../tests + "/${name}.sh") ] ++ args.files or [ ];
      }
    );

  # tests/<name>/expr.nix, called with `args`, must equal expected.nix.
  evalTest =
    name: args:
    let
      got = import (../tests + "/${name}/expr.nix") args;
      want = import (../tests + "/${name}/expected.nix");
    in
    if got == want then
      pkgs.runCommandLocal "check-${name}" { } "touch $out"
    else
      throw "${name}: got ${builtins.toJSON got}, want ${builtins.toJSON want}";

  # Every mac task sources _lib, so a task test reads the whole directory.
  tasks = ../mise-tasks/mac;
  spotlight = ../modules/darwin/spotlight/spotlight.sh;
in
{
  closure = mac.system;

  # Every formatter and file linter in treefmt.nix; fails when one would
  # change a file or reports a finding.
  formatting = treefmt.config.build.check self;

  # mac tasks, driven through fixtures and stubs.
  generations = shellTest "generations" {
    files = [ tasks ];
    tools = [ pkgs.jq ];
    env.MAC_EXPECTED = expected;
  };
  mac-clean = shellTest "mac-clean" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      findutils
      jq
    ];
    env.MAC_EXPECTED = expected;
  };
  mac-diff = shellTest "mac-diff" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      findutils
      gawk
      gnugrep
      gnused
      jq
    ];
  };
  mac-restore = shellTest "mac-restore" { files = [ tasks ]; };
  # The mac program and its completion, against fixture tasks and the real
  # task headers.
  mac-cli = shellTest "mac-cli" {
    files = [
      tasks
      ../modules/home/mac/mac-cli.sh
      ../modules/home/mac/mac-completion.zsh
    ];
    tools = with pkgs; [
      coreutils
      git
      gnugrep
      gnused
      zsh
    ];
    # git reads no configuration from the machine that builds the check.
    env = {
      GIT_CONFIG_GLOBAL = "/dev/null";
      GIT_CONFIG_NOSYSTEM = "1";
    };
  };
  mac-apply = shellTest "mac-apply" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      gawk
      jq
    ];
  };
  mac-update = shellTest "mac-update" { files = [ tasks ]; };
  mac-pull = shellTest "mac-pull" {
    files = [ tasks ];
    tools = [ pkgs.git ];
  };
  mac-status = shellTest "mac-status" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      gawk
      git
      jq
    ];
  };
  mac-updates = shellTest "mac-updates" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      git
      gnugrep
      jq
    ];
    # git reads no configuration from the machine that builds the check.
    env = {
      GIT_CONFIG_GLOBAL = "/dev/null";
      GIT_CONFIG_NOSYSTEM = "1";
    };
  };
  taps = shellTest "taps" { files = [ tasks ]; };
  homebrew-cleanup = shellTest "homebrew-cleanup" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      gawk
      jq
    ];
  };
  doctor-defaults = shellTest "doctor-defaults" {
    files = [ tasks ];
    tools = [ pkgs.jq ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  at-login = shellTest "at-login" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      gawk
      gnugrep
      gnused
      jq
    ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  doctor-homebrew = shellTest "doctor-homebrew" {
    files = [ tasks ];
    tools = [ pkgs.jq ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  doctor-power = shellTest "doctor-power" {
    files = [ tasks ];
    tools = with pkgs; [
      gawk
      gnugrep
      gnused
      jq
    ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  doctor-xcode = shellTest "doctor-xcode" {
    files = [ tasks ];
    tools = [ pkgs.jq ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  doctor-firewall = shellTest "doctor-firewall" {
    files = [ tasks ];
    tools = [ pkgs.jq ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  doctor-apps = shellTest "doctor-apps" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      gawk
      gnugrep
      gnused
      jq
    ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  doctor-agents = shellTest "doctor-agents" {
    files = [ tasks ];
    tools = with pkgs; [
      coreutils
      findutils
      jq
    ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  doctor-signing = shellTest "doctor-signing" {
    files = [ tasks ];
    tools = with pkgs; [
      jq
      openssh
    ];
    env.MAC_GENERATED_EXPECTED = expected;
  };
  mac-inventory = shellTest "mac-inventory" {
    files = [ tasks ];
    tools = with pkgs; [
      gnugrep
      jq
    ];
    env = {
      MAC_GENERATED_INVENTORY = inventory;
      MAC_GENERATED_EXPECTED = expected;
    };
  };
  # The mac JSON contract: every command's schema holds the generated
  # inventory, real output from the task fixtures and the examples in
  # docs/json.md, which macbar's copy of the schemas must keep matching.
  json-schemas = shellTest "json-schemas" {
    files = [
      tasks
      ../docs/json.md
      ../docs/schemas/diff.schema.json
      ../docs/schemas/doctor.schema.json
      ../docs/schemas/inventory.schema.json
      ../docs/schemas/status.schema.json
      ../docs/schemas/updates.schema.json
    ];
    tools = with pkgs; [
      check-jsonschema
      coreutils
      gawk
      git
      gnugrep
      jq
    ];
    env = {
      MAC_GENERATED_INVENTORY = inventory;
      MAC_GENERATED_EXPECTED = expected;
    };
  };
  # macbar's declared settings and the preferences file its Settings window
  # writes, validated by the pinned macbar with --check-settings and
  # --checkout, so a value macbar would refuse at startup fails the gate
  # instead of the agent.
  macbar-settings =
    let
      args = hm.launchd.agents.macbar.config.ProgramArguments;
      at = lib.lists.findFirstIndex (arg: arg == "--settings") null args;
      file = if at != null && at + 1 < lib.length args then builtins.elemAt args (at + 1) else null;
      # The checkout holds the preferences file the declared settings name.
      # Reading the generated settings here to learn its path would import
      # from a derivation, which the gate avoids (see settings-why).
      checkout = fs.toSource {
        root = ../.;
        fileset = fs.unions [ ../modules/home/macbar.json ];
      };
    in
    # A failing build rather than an evaluation error, so the other checks
    # still run and report.
    pkgs.runCommandLocal "check-macbar-settings" { } (
      if file == null then
        ''
          echo "macbar-settings: the macbar agent passes no --settings file" >&2
          exit 1
        ''
      else
        ''
          ${lib.escapeShellArg (builtins.head args)} --check-settings ${lib.escapeShellArg file} --checkout ${lib.escapeShellArg checkout}
          touch $out
        ''
    );
  spotlight = shellTest "spotlight" {
    files = [ tasks ];
    tools = [ pkgs.jq ];
  };

  # The activation script, run without root against fixture tools.
  spotlight-volumes = shellTest "spotlight-volumes" {
    files = [ spotlight ];
    tools = [ pkgs.jq ];
  };
  spotlight-privacy = shellTest "spotlight-privacy" {
    files = [ spotlight ];
    tools = [ pkgs.jq ];
  };

  # The signing wrapper against a real ssh-agent, with stub op and security.
  git-ssh-sign = shellTest "git-ssh-sign" {
    files = [ ../modules/home/signing/git-ssh-sign.sh ];
    tools = with pkgs; [
      openssh
      procps
    ];
  };

  # The budget parser and allowlist against fixture logs; the real closure
  # dry-run is check.yml's step, not a sandboxed check.
  build-budget = shellTest "build-budget" {
    files = [
      ../scripts/build-budget.sh
      ../scripts/build-budget.allow
    ];
    tools = with pkgs; [
      gawk
      gnugrep
      gnused
    ];
  };

  # The pinned-release bump script's feed source against a fixture feed and
  # asset, with curl, nix, plutil and codesign stubbed; no network and no build.
  bump-release = shellTest "bump-release" {
    files = [
      ../scripts/bump-release.sh
      ../packages/thymer.nix
    ];
    tools = with pkgs; [
      coreutils
      diffutils
      gawk
      gnugrep
      gnused
      jq
    ];
  };

  cask-membership = evalTest "cask-membership" { inherit lib; };

  # How the inventory reads a setting's reason, against a fixture laid out
  # like the defaults files.
  why-comments = evalTest "why-comments" { inherit lib; };

  # AGENTS.md: every preference gets a comment saying why. A setting the
  # inventory finds no reason for fails here.
  settings-why =
    let
      # The generated text, not the `inventory` derivation: reading a build
      # output would make evaluation build it first.
      inherit (builtins.fromJSON hm.home.file.".config/mac/inventory.json".text) settings;
      without = map (setting: setting.option) (builtins.filter (setting: setting.why == null) settings);
      list = options: lib.concatMapStrings (option: "\n  ${option}") options;
      report =
        lib.optionalString (without != [ ])
          "settings-why: give each of these a comment saying why, on the lines directly above it or above its group:${list without}\n";
    in
    # A failing build rather than an evaluation error, so the other checks
    # still run and report.
    pkgs.runCommandLocal "check-settings-why" { inherit report; } ''
      if [ -n "$report" ]; then
        printf '%s' "$report" >&2
        exit 1
      fi
      touch $out
    '';

  # ADR 0008's mise invariant as generated: activation on, shims off. It
  # takes only the generated Home Manager files, so it never builds the
  # system closure. One directory holds the startup surfaces, so adding one
  # is one entry; a name must not start with a dot, because the test skips
  # dotfiles when it globs.
  mise-activation = shellTest "mise-activation" {
    tools = with pkgs; [
      jq
      remarshal
    ];
    env = {
      MISE_ZSH_INTEGRATION = builtins.toJSON hm.programs.mise.enableZshIntegration;
      MISE_GLOBAL_CONFIG = hm.xdg.configFile."mise/config.toml".source;
      MISE_SURFACES = pkgs.linkFarm "mise-activation-surfaces" [
        {
          name = "zshrc";
          path = pkgs.writeText "zshrc" hm.home.file."./.zshrc".text;
        }
        {
          name = "zshenv";
          path = pkgs.writeText "zshenv" hm.home.file."./.zshenv".text;
        }
        {
          name = "programs.zsh.envExtra";
          path = pkgs.writeText "zsh-env-extra" hm.programs.zsh.envExtra;
        }
        {
          name = "home.sessionPath";
          path = pkgs.writeText "session-path" (builtins.concatStringsSep "\n" hm.home.sessionPath);
        }
        {
          name = "home.sessionVariables";
          path = pkgs.writeText "session-variables" (
            builtins.concatStringsSep "\n" (
              lib.mapAttrsToList (name: value: "${name}=${toString value}") hm.home.sessionVariables
            )
          );
        }
        {
          name = "home.sessionVariablesExtra";
          path = pkgs.writeText "session-variables-extra" hm.home.sessionVariablesExtra;
        }
      ];
    };
  };

  # hk.pkl is not Nix; validate it with the same hk the machine runs.
  hk = check "hk" {
    files = [ ../hk.pkl ];
    tools = [ lintTools.hk ];
    script = "hk validate --deny-warnings";
  };

  # The workflows are code too: actionlint for syntax and expressions, pinact
  # for full-SHA pins, zizmor for the rest. All three run offline so the
  # sandbox needs no network. Every action, Factory's included, is pinned by
  # commit hash.
  workflows = check "workflows" {
    files = [
      ../.github
      ../zizmor.yml
    ];
    tools = with lintTools; [
      actionlint
      pinact
      zizmor
    ];
    script = ''
      actionlint .github/workflows/*.yml
      pinact run --check --fix=false --no-api
      zizmor --offline --config zizmor.yml .github
    '';
  };

  # WA-009's canary: the global git hooks are what hk installs.
  hk-hooks = shellTest "hk-hooks" {
    files = [ ];
    tools = [
      lintTools.hk
      self.packages.${pkgs.stdenv.hostPlatform.system}.mise
      pkgs.git
      pkgs.jq
    ];
    env = {
      MAC_DECLARED_HOOKS = builtins.toJSON hm.programs.git.settings.hook;
      MAC_PROFILE_BIN = "${hm.home.profileDirectory}/bin";
    };
  };

  # Every canary in ./workaround-canaries.nix still sees the upstream reason
  # for its workaround. One that does not names the workaround to remove.
  workaround-canaries =
    let
      canaries = import ./workaround-canaries.nix { inherit lib self mac; };
      gone = lib.filterAttrs (_: canary: !canary.holds) canaries;
      report = lib.optionalString (gone != { }) ''
        workaround-canaries: the reason for these is gone. Remove each
        workaround and its docs/workarounds.md entry, or move its canary if
        the reason moved:
        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (id: canary: "${id} no longer holds: ${canary.reason}") gone
        )}
      '';
    in
    # A failing build rather than an evaluation error, so the other checks
    # still run and report.
    pkgs.runCommandLocal "check-workaround-canaries" { inherit report; } ''
      if [ -n "$report" ]; then
        printf '%s' "$report" >&2
        exit 1
      fi
      touch $out
    '';

  # Every WA-NNN the code cites has an entry in docs/workarounds.md, and every
  # entry there is cited and says how it is checked; the script lists the
  # code it reads.
  workarounds = shellTest "workarounds" {
    files = [
      ../docs/workarounds.md
      ../modules
      ../hosts
      ../vars
      ../packages
      ../lib
      ../flake.nix
      ../checks
      ../scripts
      ../mise-tasks
      ../treefmt.nix
      ../.github
    ];
  };
}

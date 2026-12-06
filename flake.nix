{
  description = "ranokay's macOS, declared in Nix";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    determinate.url = "github:DeterminateSystems/determinate/main";

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    # The taps are the cask catalog, so their revisions are part of the pin:
    # a cask version moves only when an update PR bumps these inputs
    # ([ADR 0007](docs/adr/0007-homebrew.md)). CompressO is the one declared
    # cask outside homebrew-cask.
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };

    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };

    compresso-tap = {
      url = "github:codeforreal1/homebrew-tap";
      flake = false;
    };

    nix-plist-manager = {
      url = "github:SushyDev/nix-plist-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # No nixpkgs follows: llm-agents is cached against its own nixpkgs pin.
    llm-agents.url = "github:numtide/llm-agents.nix";

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # A prebuilt nix-index database for comma and command-not-found; nothing
    # indexes nixpkgs locally.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      nix-darwin,
      treefmt-nix,
      ...
    }:
    let
      system = "aarch64-darwin";
      # Periphery Pro is proprietary, so the flake's own package set gets a
      # scoped exception; nothing else may be unfree in this evaluation.
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfreePredicate = pkg: nixpkgs.lib.getName pkg == "periphery-cli";
      };
      mac = self.darwinConfigurations.mac;
      vars = import ./vars;
      # The mac user's Home Manager config. Checks read the generated outputs
      # from it, so they assert what activation writes, not the .nix text.
      hm = mac.config.home-manager.users.${vars.username};

      # The expectations doctor and clean read, built from the same Home
      # Manager text the activation writes. The fixture test consumes it so
      # the retention policy comes from the generated file, not a test copy.
      expected = pkgs.writeText "mac-expected.json" hm.home.file.".config/mac/expected.json".text;

      # Formatters and file linters, configured once in treefmt.nix: `nix fmt`,
      # the `formatting` check and the pre-commit hook all run this (ADR 0018).
      treefmt = treefmt-nix.lib.evalModule pkgs ./treefmt.nix;

      # One definition for the linters: the gate runs these derivations, and
      # the flake devShell supplies the same binaries to hk's steps. A tool
      # lives here, never as a global install (ADR 0008).
      lintTools = {
        inherit (pkgs) actionlint pinact zizmor;
        treefmt = treefmt.config.build.wrapper;
        inherit (self.packages.${system}) hk;
      };
    in
    {
      darwinConfigurations.mac = nix-darwin.lib.darwinSystem {
        inherit system;
        specialArgs = {
          inherit inputs vars;
        };
        modules = [ ./hosts/mac ];
      };

      # Pinned rebuild tool: `nix run .#darwin-rebuild -- switch --flake .#mac`
      packages.${system} = {
        inherit (nix-darwin.packages.${system}) darwin-rebuild;
        hk = pkgs.callPackage ./packages/hk.nix { };
        mise = pkgs.callPackage ./packages/mise.nix { };
        periphery-cli = pkgs.callPackage ./packages/periphery-cli.nix { };
        # The same declarations Home Manager writes as expected.json, so
        # `mac diff` lists casks from one source instead of a second copy.
        inherit expected;
        default = self.packages.${system}.darwin-rebuild;
      };

      formatter.${system} = lintTools.treefmt;

      devShells.${system}.default = pkgs.mkShell {
        packages = builtins.attrValues lintTools;
      };

      checks.${system} = {
        closure = mac.system;

        # Every formatter and file linter in treefmt.nix; fails when one would
        # change a file or reports a finding.
        formatting = treefmt.config.build.check self;

        generations =
          pkgs.runCommandLocal "check-generations"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              export MAC_EXPECTED=${expected}
              bash ${self}/tests/generations.sh
              touch $out
            '';

        # The closure diff truncation and the lock age are shell logic with a
        # regression each; fixtures drive the task's own helpers.
        mac-diff =
          pkgs.runCommandLocal "check-mac-diff"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.gawk
                pkgs.gnugrep
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              bash ${self}/tests/mac-diff.sh
              touch $out
            '';

        # Restore pauses at each section; apply activates the closure it
        # guarded; the defaults row counts unreadable values separately.
        mac-restore = pkgs.runCommandLocal "check-mac-restore" { nativeBuildInputs = [ pkgs.bash ]; } ''
          export HOME=$TMPDIR
          bash ${self}/tests/mac-restore.sh
          touch $out
        '';

        mac-apply =
          pkgs.runCommandLocal "check-mac-apply"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              bash ${self}/tests/mac-apply.sh
              touch $out
            '';

        doctor-defaults =
          pkgs.runCommandLocal "check-doctor-defaults"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              export MAC_GENERATED_EXPECTED=${expected}
              bash ${self}/tests/doctor-defaults.sh
              touch $out
            '';

        mac-status =
          pkgs.runCommandLocal "check-mac-status"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.gawk
                pkgs.git
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              bash ${self}/tests/mac-status.sh
              touch $out
            '';

        taps = pkgs.runCommandLocal "check-taps" { nativeBuildInputs = [ pkgs.bash ]; } ''
          export HOME=$TMPDIR
          bash ${self}/tests/taps.sh
          touch $out
        '';

        homebrew-cleanup =
          pkgs.runCommandLocal "check-homebrew-cleanup"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.gawk
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              bash ${self}/tests/homebrew-cleanup.sh
              touch $out
            '';

        spotlight =
          pkgs.runCommandLocal "check-spotlight"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              bash ${self}/tests/spotlight.sh
              touch $out
            '';

        spotlight-volumes =
          pkgs.runCommandLocal "check-spotlight-volumes"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              bash ${self}/tests/spotlight-volumes.sh
              touch $out
            '';

        spotlight-privacy =
          pkgs.runCommandLocal "check-spotlight-privacy"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              bash ${self}/tests/spotlight-privacy.sh
              touch $out
            '';

        doctor-homebrew =
          pkgs.runCommandLocal "check-doctor-homebrew"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jq
              ];
            }
            ''
              export HOME=$TMPDIR
              export MAC_GENERATED_EXPECTED=${expected}
              bash ${self}/tests/doctor-homebrew.sh
              touch $out
            '';

        # The membership helper is pure evaluation, so its fixture asserts
        # there and the failed check stops the gate before activation.
        cask-membership =
          let
            caskLib = import ./lib/cask-membership.nix { inherit (pkgs) lib; };
            tokens = {
              "homebrew/homebrew-cask" = caskLib.tokensAt ./tests/fixtures/cask-tap/homebrew-cask;
              "codeforreal1/homebrew-tap" = caskLib.tokensAt ./tests/fixtures/cask-tap/compresso-tap;
            };
            got = map (caskLib.missing tokens) [
              [ "aldente" ]
              [ "compresso" ]
              [ "homebrew/cask/aldente" ]
              [ "homebrew/homebrew-cask/aldente" ]
              [ "font-fixture" ]
              [ "codeforreal1/tap/compresso" ]
              [ "codeforreal1/homebrew-tap/compresso" ]
              [ "homebrew/homebrew-cask/compresso" ]
              [
                "no-such-cask"
                "codeforreal1/tap/no-such-cask"
              ]
            ];
            want = [
              [ ]
              [ ]
              [ ]
              [ ]
              [ ]
              [ ]
              [ ]
              [ "homebrew/homebrew-cask/compresso" ]
              [
                "no-such-cask"
                "codeforreal1/tap/no-such-cask"
              ]
            ];
            malformed = [
              ""
              "homebrew/aldente"
              "homebrew/homebrew-cask/aldente/extra"
              "homebrew//aldente"
            ];
            accepted = map (
              spec: (builtins.tryEval (builtins.deepSeq (caskLib.provides tokens spec) null)).success
            ) malformed;
          in
          if got == want && builtins.all (success: success == false) accepted then
            pkgs.runCommandLocal "check-cask-membership" { } ''
              touch $out
            ''
          else
            throw "cask-membership fixture: got ${builtins.toJSON got}, malformed accepted ${builtins.toJSON accepted}";

        # ADR 0008's mise invariant as generated: activation on, shims off.
        # It takes only the generated Home Manager files, so it never builds
        # the system closure.
        mise-activation =
          pkgs.runCommandLocal "check-mise-activation"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jq
                pkgs.remarshal
              ];
              enableZshIntegration = builtins.toJSON hm.programs.mise.enableZshIntegration;
              # One directory of startup surfaces, so adding a surface is one
              # entry here and the fixture scans all of them without a second
              # list to keep in sync. A name must not start with a dot: the
              # fixture globs the directory and skips dotfiles.
              surfaces = pkgs.linkFarm "mise-activation-surfaces" [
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
                      pkgs.lib.mapAttrsToList (name: value: "${name}=${toString value}") hm.home.sessionVariables
                    )
                  );
                }
                {
                  name = "home.sessionVariablesExtra";
                  path = pkgs.writeText "session-variables-extra" hm.home.sessionVariablesExtra;
                }
              ];
              globalConfig = hm.xdg.configFile."mise/config.toml".source;
            }
            ''
              export HOME=$TMPDIR
              export MISE_ZSH_INTEGRATION=$enableZshIntegration
              export MISE_SURFACES=$surfaces
              export MISE_GLOBAL_CONFIG=$globalConfig
              bash ${self}/tests/mise-activation.sh
              touch $out
            '';

        # hk.pkl is not Nix; validate it with the same hk the machine runs.
        hk = pkgs.runCommandLocal "check-hk" { nativeBuildInputs = [ lintTools.hk ]; } ''
          cd ${self}
          export HOME=$TMPDIR
          hk validate --deny-warnings
          touch $out
        '';

        # The workflows are code too: actionlint for syntax and expressions,
        # pinact for full-SHA pins, zizmor for the rest. All three run offline
        # so the sandbox needs no network. Factory release tags are exempt
        # from hash pinning (Factory ADR 0010) in .pinact.yaml and zizmor.yml.
        workflows =
          pkgs.runCommandLocal "check-workflows"
            {
              nativeBuildInputs = [
                lintTools.actionlint
                lintTools.pinact
                lintTools.zizmor
              ];
            }
            ''
              cd ${self}
              export HOME=$TMPDIR
              actionlint .github/workflows/*.yml
              pinact run --check --fix=false --no-api
              zizmor --offline --config zizmor.yml .github
              touch $out
            '';

        # The budget parser and allowlist against fixture logs; the real
        # closure dry-run is check.yml's step, not a sandboxed check.
        build-budget =
          pkgs.runCommandLocal "check-build-budget"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.gawk
                pkgs.gnugrep
                pkgs.gnused
              ];
            }
            ''
              export HOME=$TMPDIR
              bash ${self}/tests/build-budget.sh
              touch $out
            '';
      };
    };
}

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
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      nix-darwin,
      ...
    }:
    let
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
      mac = self.darwinConfigurations.mac;
      vars = import ./vars;

      # The expectations doctor and clean read, built from the same Home
      # Manager text the activation writes. The fixture test consumes it so
      # the retention policy comes from the generated file, not a test copy.
      expected =
        pkgs.writeText "mac-expected.json"
          mac.config.home-manager.users.${vars.username}.home.file.".config/mac/expected.json".text;

      # One definition for the linters: the gate runs these derivations, and
      # the flake devShell hands the same ones to hk's pre-commit hook.
      lintTools = with pkgs; {
        inherit
          deadnix
          nixfmt
          shellcheck
          statix
          ;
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
        mise = pkgs.callPackage ./packages/mise.nix { };
        # The same declarations Home Manager writes as expected.json, so
        # `mac diff` lists casks from one source instead of a second copy.
        inherit expected;
        default = self.packages.${system}.darwin-rebuild;
      };

      # nixfmt-tree wraps lintTools.nixfmt, so `nix fmt` and the gate format
      # with the same binary.
      formatter.${system} = pkgs.nixfmt-tree;

      devShells.${system}.default = pkgs.mkShell {
        packages = builtins.attrValues lintTools;
      };

      checks.${system} = {
        closure = mac.system;

        formatting =
          pkgs.runCommandLocal "check-formatting" { nativeBuildInputs = [ lintTools.nixfmt ]; }
            ''
              cd ${self}
              find . -name '*.nix' -print0 | xargs -0 nixfmt --check
              touch $out
            '';

        statix = pkgs.runCommandLocal "check-statix" { nativeBuildInputs = [ lintTools.statix ]; } ''
          cd ${self}
          statix check .
          touch $out
        '';

        deadnix = pkgs.runCommandLocal "check-deadnix" { nativeBuildInputs = [ lintTools.deadnix ]; } ''
          deadnix --fail ${self}
          touch $out
        '';

        shellcheck =
          pkgs.runCommandLocal "check-shellcheck" { nativeBuildInputs = [ lintTools.shellcheck ]; }
            ''
              shellcheck ${self}/scripts/*.sh ${self}/tests/*.sh
              find ${self}/mise-tasks -type f -print0 | xargs -0 shellcheck
              touch $out
            '';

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

        taps = pkgs.runCommandLocal "check-taps" { nativeBuildInputs = [ pkgs.bash ]; } ''
          export HOME=$TMPDIR
          bash ${self}/tests/taps.sh
          touch $out
        '';

        # hk.pkl is not Nix; validate it with the same hk the machine runs.
        hk = pkgs.runCommandLocal "check-hk" { nativeBuildInputs = [ pkgs.hk ]; } ''
          cd ${self}
          export HOME=$TMPDIR
          hk validate --deny-warnings
          touch $out
        '';
      };
    };
}

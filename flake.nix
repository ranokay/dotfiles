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

    # FlakeHub's 3.x releases, not the main branch: the daily update moves
    # Determinate only to a published release.
    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/3";

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    # The taps are the cask catalog, so their revisions are part of the pin:
    # the weekly update PR bumps these inputs, and the next `mac apply`
    # upgrades the installed casks to the pinned versions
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
      nix-darwin,
      treefmt-nix,
      ...
    }:
    let
      system = "aarch64-darwin";
      mac = self.darwinConfigurations.mac;
      # The host's package set: one nixpkgs instance and one unfree allowlist
      # (hosts/mac) for the system, the flake's packages and the checks.
      inherit (mac) pkgs;
      vars = import ./vars;
      # The mac user's Home Manager config. Checks read the generated outputs
      # from it, so they assert what activation writes, not the .nix text.
      hm = mac.config.home-manager.users.${vars.username};

      # The expectations doctor and clean read, built from the same Home
      # Manager text the activation writes. The fixture test consumes it so
      # the retention policy comes from the generated file, not a test copy.
      expected = pkgs.writeText "mac-expected.json" hm.home.file.".config/mac/expected.json".text;
      # The Map's inventory, from the same text, for the inventory checks.
      inventory = pkgs.writeText "mac-inventory.json" hm.home.file.".config/mac/inventory.json".text;

      # Formatters and file linters, configured once in treefmt.nix: `nix fmt`,
      # the `formatting` check and the pre-commit hook all run this (ADR 0018).
      treefmt = treefmt-nix.lib.evalModule pkgs ./treefmt.nix;

      # One definition for the linters: the gate runs these derivations, and
      # the flake devShell supplies the same binaries to hk's steps. A tool
      # lives here, never as a global install (ADR 0008).
      lintTools = {
        inherit (pkgs)
          actionlint
          hk
          pinact
          zizmor
          ;
        treefmt = treefmt.config.build.wrapper;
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
        macbar = pkgs.callPackage ./packages/macbar.nix { };
        mise = pkgs.callPackage ./packages/mise.nix { };
        periphery-cli = pkgs.callPackage ./packages/periphery-cli.nix { };
        thymer = pkgs.callPackage ./packages/thymer.nix { };
        # The same declarations Home Manager writes as expected.json, so
        # `mac diff` lists casks from one source instead of a second copy.
        inherit expected;
        default = self.packages.${system}.darwin-rebuild;
      };

      formatter.${system} = lintTools.treefmt;

      devShells.${system}.default = pkgs.mkShell {
        packages = builtins.attrValues lintTools;
      };

      checks.${system} = import ./checks {
        inherit
          pkgs
          self
          mac
          hm
          expected
          inventory
          treefmt
          lintTools
          ;
      };
    };
}

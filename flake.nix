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
      inherit (nixpkgs) lib;
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
      mac = self.darwinConfigurations.mac;
    in
    {
      darwinConfigurations.mac = nix-darwin.lib.darwinSystem {
        inherit system;
        specialArgs = { inherit inputs; };
        modules = [ ./hosts/mac ];
      };

      # Pinned rebuild tool: `nix run .#darwin-rebuild -- switch --flake .#mac`
      packages.${system} = {
        inherit (nix-darwin.packages.${system}) darwin-rebuild;
        mise = pkgs.callPackage ./packages/mise.nix { };
        default = self.packages.${system}.darwin-rebuild;
      };

      formatter.${system} = pkgs.nixfmt-tree;

      checks.${system} = {
        closure = mac.system;

        formatting =
          pkgs.runCommandLocal "check-formatting" { nativeBuildInputs = [ pkgs.nixfmt-tree ]; }
            ''
              cd ${self}
              ${lib.getExe pkgs.nixfmt-tree} --ci --tree-root . .
              touch $out
            '';

        statix = pkgs.runCommandLocal "check-statix" { nativeBuildInputs = [ pkgs.statix ]; } ''
          cd ${self}
          statix check .
          touch $out
        '';

        deadnix = pkgs.runCommandLocal "check-deadnix" { nativeBuildInputs = [ pkgs.deadnix ]; } ''
          deadnix --fail ${self}
          touch $out
        '';

        shellcheck = pkgs.runCommandLocal "check-shellcheck" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
          shellcheck ${self}/scripts/*.sh
          touch $out
        '';
      };
    };
}

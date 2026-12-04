# A declared cask must be provided by one of the pinned taps, and a
# tap-qualified token (`user/repo/token`) only by the tap it names. Evaluation
# reads the tap trees, so a token that left the catalog fails `nix flake check`
# before activation tries to install it ([ADR 0007](../docs/adr/0007-homebrew.md)).
{ lib }:
rec {
  # Every cask token a tap provides. homebrew-cask keeps one directory per
  # initial (`Casks/a/aldente.rb`); a third-party tap may keep them at the root
  # (`Casks/compresso.rb`).
  tokensAt =
    tap:
    let
      root = tap + "/Casks";
      entries = if builtins.pathExists root then builtins.readDir root else { };
      names = builtins.attrNames entries;
      regular = name: (entries.${name} or null) == "regular";
      directory = name: (entries.${name} or null) == "directory";
      token = name: lib.removeSuffix ".rb" name;
      top = map token (builtins.filter (name: regular name && lib.hasSuffix ".rb" name) names);
      nested = lib.concatMap (
        dir:
        map token (
          builtins.filter (lib.hasSuffix ".rb") (builtins.attrNames (builtins.readDir (root + "/${dir}")))
        )
      ) (builtins.filter directory names);
    in
    top ++ nested;

  # A bare token matches any pinned tap. A three-part name matches only its tap,
  # in either the short (`user/tap`) or full (`user/homebrew-tap`) form.
  provided =
    tokens: cask:
    let
      parts = lib.splitString "/" cask;
      token = lib.last parts;
      user = builtins.elemAt parts 0;
      repo = builtins.elemAt parts 1;
      tapNames =
        if lib.hasPrefix "homebrew-" repo then
          [
            "${user}/${repo}"
            "${user}/${lib.removePrefix "homebrew-" repo}"
          ]
        else
          [
            "${user}/${repo}"
            "${user}/homebrew-${repo}"
          ];
    in
    if builtins.length parts == 3 then
      lib.any (name: builtins.elem token (tokens.${name} or [ ])) tapNames
    else
      lib.any (list: builtins.elem token list) (builtins.attrValues tokens);

  missing = tokens: casks: lib.filter (cask: !(provided tokens cask)) casks;
}

# A declared cask must be provided by one of the pinned taps, and a
# tap-qualified token (`user/repo/token`) only by the tap it names. Evaluation
# reads the tap trees, so a token that left the catalog fails `nix flake check`
# before activation tries to install it ([ADR 0007](../docs/adr/0007-homebrew.md)).
{ lib }:
let
  # A cask spec is a bare token or `user/tap/token`.
  parse =
    cask:
    let
      parts = lib.splitString "/" cask;
    in
    {
      token = lib.last parts;
      tap =
        if builtins.length parts == 3 then
          "${builtins.elemAt parts 0}/${builtins.elemAt parts 1}"
        else
          null;
    };

  # Homebrew accepts a tap with or without its `homebrew-` prefix.
  tapNames =
    tap:
    let
      parts = lib.splitString "/" tap;
      user = builtins.elemAt parts 0;
      repo = builtins.elemAt parts 1;
    in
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

  provides =
    tokens: cask:
    let
      spec = parse cask;
    in
    if spec.tap == null then
      lib.any (list: builtins.elem spec.token list) (builtins.attrValues tokens)
    else
      lib.any (name: builtins.elem spec.token (tokens.${name} or [ ])) (tapNames spec.tap);
in
{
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

  inherit provides;
  missing = tokens: casks: lib.filter (cask: !(provides tokens cask)) casks;
}

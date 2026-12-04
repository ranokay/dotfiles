# A declared cask must be provided by one of the pinned taps, and a
# tap-qualified token (`user/repo/token`) only by the tap it names. Evaluation
# reads the tap trees, so a token that left the catalog fails `nix flake check`
# before activation tries to install it ([ADR 0007](../docs/adr/0007-homebrew.md)).
{ lib }:
let
  # Taking `last` alone would read `user/token` as a bare token and let any
  # pinned tap satisfy it, so only the two documented shapes are accepted
  # ([ADR 0007](../docs/adr/0007-homebrew.md)).
  parse =
    cask:
    let
      parts = lib.splitString "/" cask;
      count = builtins.length parts;
      valid = (count == 1 || count == 3) && !(lib.any (part: part == "") parts);
    in
    if valid then
      {
        token = lib.last parts;
        tap = if count == 3 then "${builtins.elemAt parts 0}/${builtins.elemAt parts 1}" else null;
      }
    else
      throw ''cask-membership: "${cask}" is neither a bare token nor user/tap/token'';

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
  # Every cask token a tap provides, at any depth: homebrew-cask keeps one
  # directory per initial (`Casks/a/aldente.rb`) and the font casks one more
  # (`Casks/font/font-3/font-3270.rb`); a third-party tap may keep them at the
  # root (`Casks/compresso.rb`).
  tokensAt =
    tap:
    let
      root = tap + "/Casks";
      walk =
        dir:
        let
          entries = builtins.readDir dir;
        in
        lib.concatMap (
          name:
          let
            type = entries.${name};
          in
          if type == "directory" then
            walk (dir + "/${name}")
          else if type == "regular" && lib.hasSuffix ".rb" name then
            [ (lib.removeSuffix ".rb" name) ]
          else
            [ ]
        ) (builtins.attrNames entries);
    in
    if builtins.pathExists root then walk root else [ ];

  inherit provides;
  missing = tokens: casks: lib.filter (cask: !(provides tokens cask)) casks;
}

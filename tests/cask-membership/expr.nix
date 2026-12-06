# Cask membership is pure evaluation, so its fixture is an eval test: the
# checks compare this with expected.nix and stop the gate before activation.
{ lib }:
let
  caskLib = import ../../lib/cask-membership.nix { inherit lib; };
  tokens = {
    "homebrew/homebrew-cask" = caskLib.tokensAt ../fixtures/cask-tap/homebrew-cask;
    "codeforreal1/homebrew-tap" = caskLib.tokensAt ../fixtures/cask-tap/compresso-tap;
  };
  malformed = [
    ""
    "homebrew/aldente"
    "homebrew/homebrew-cask/aldente/extra"
    "homebrew//aldente"
  ];
in
{
  missing = map (caskLib.missing tokens) [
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
  # A malformed spec must throw, never resolve.
  malformedAccepted = map (
    spec: (builtins.tryEval (builtins.deepSeq (caskLib.provides tokens spec) null)).success
  ) malformed;
}

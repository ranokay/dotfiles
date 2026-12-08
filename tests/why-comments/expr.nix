# The reason lib/why.nix reads for each key of the fixture, from the key's
# position and then its group's, as `mac inventory` reads the defaults files.
{ lib }:
let
  whyLib = import ../../lib/why.nix { inherit lib; };
  file = ../fixtures/why-comments.nix;
  text = builtins.readFile file;
  fixture = import file;
in
# A generated key has no position of its own, so the group's reason covers it.
{
  unpositioned = whyLib.nearest text [
    null
    (builtins.unsafeGetAttrPos "covered" fixture)
  ];
}
// lib.mapAttrs (
  group: keys:
  lib.mapAttrs (
    key: _:
    whyLib.nearest text [
      (builtins.unsafeGetAttrPos key keys)
      (builtins.unsafeGetAttrPos group fixture)
    ]
  ) keys
) fixture

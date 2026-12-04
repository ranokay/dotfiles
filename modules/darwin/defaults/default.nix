# Settings that macOS exposes as typed preferences go through
# `system.defaults`. Anything that is per-user and only reachable through an
# untyped key goes through nix-plist-manager in
# `modules/home/defaults.nix`. No key is written by both.
{ ... }:
{
  imports = [
    ./system.nix
    ./plist.nix
    ./spotlight.nix
  ];
}

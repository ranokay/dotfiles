# Fonts come from nixpkgs, never a font cask: the cask and this list would
# install two copies of one family (AGENTS.md rule 1, ADR 0007). nix-darwin
# links them into /Library/Fonts/Nix Fonts and removes a dropped one at the
# next activation.
{ pkgs, ... }:
{
  # The families the four former font casks provided: Geist, Geist Mono,
  # JetBrains Mono and JetBrainsMono Nerd Font Mono.
  fonts.packages = [
    pkgs.geist-font
    pkgs.jetbrains-mono
    pkgs.nerd-fonts.jetbrains-mono
  ];
}

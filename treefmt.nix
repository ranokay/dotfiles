# One formatter and lint configuration for `nix fmt`, the `formatting` flake
# check and the pre-commit hook (ADR 0018). Formatters rewrite files; the
# checkers (typos, shellcheck, statix's unfixable lints) fail instead, so the
# check fails on either.
{ lib, pkgs, ... }:
let
  # The mac tasks are bash without an extension; shfmt and shellcheck read
  # them by path.
  tasks = [ "mise-tasks/mac/*" ];
in
{
  projectRootFile = "flake.nix";

  programs = {
    nixfmt.enable = true;
    statix.enable = true;
    deadnix.enable = true;
    shfmt = {
      enable = true;
      indent_size = 2;
      # -s rewrites expressions; formatting should not change what code says.
      simplify = false;
    };
    shellcheck.enable = true;
    taplo.enable = true;
    prettier.enable = true;
    # Check only: a typo fix can be wrong, so a person applies it.
    typos = {
      enable = true;
      autoFix = false;
      configFile = "typos.toml";
    };
    # Sorts only the blocks that carry its start and end markers.
    keep-sorted.enable = true;
  };

  settings = {
    global = {
      excludes = [
        # Fixtures are byte-exact inputs to the tests.
        "tests/fixtures/**"
        "flake.lock"
        "scripts/build-budget.allow"
        ".gitignore"
      ];
      # Files nobody formats, such as hk.pkl, are expected; do not warn per file.
      on-unmatched = "debug";
    };
    formatter = {
      # statix fix rewrites what it can; statix check then fails on the lints
      # it cannot fix, so the gate still sees every lint.
      statix.command = lib.mkForce (
        pkgs.writeShellScriptBin "statix-fix-check" ''
          for file in "$@"; do
            ${lib.getExe pkgs.statix} fix "$file" || exit 1
            ${lib.getExe pkgs.statix} check "$file" || exit 1
          done
        ''
      );
      shfmt = {
        options = [ "-ci" ];
        includes = tasks;
      };
      shellcheck.includes = tasks;
    };
  };
}

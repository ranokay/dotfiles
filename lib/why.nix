# The reason a declaration carries: the comment block on the lines directly
# above it. `mac inventory` reads it for each setting, so the Map shows why a
# preference is set without anyone opening the Nix file.
{ lib }:
let
  # A comment line's text, or null for any other line.
  commentText =
    line:
    let
      found = builtins.match "[[:space:]]*#[[:space:]]?(.*)" line;
    in
    if found == null then null else lib.trim (builtins.head found);

  # The comment block ending on the line above `line` (1-based) in `text`, as
  # one string, or null. A blank line or code ends the block, so a comment
  # that only precedes an earlier declaration is never borrowed.
  above =
    text: line:
    let
      lines = lib.splitString "\n" text;
      collect =
        n: acc:
        let
          found = if n < 1 then null else commentText (builtins.elemAt lines (n - 1));
        in
        if found == null then acc else collect (n - 1) ([ found ] ++ acc);
      block = lib.filter (part: part != "") (collect (line - 1) [ ]);
    in
    if block == [ ] then null else lib.concatStringsSep " " block;

  # The first reason along `positions`, the declaration's own position first
  # and then each enclosing attribute's, so a comment over a group covers the
  # keys inside it. Positions come from builtins.unsafeGetAttrPos, which has
  # none for an attribute a function generated; the group's reason still
  # covers it.
  nearest =
    text: positions:
    let
      found = lib.filter (why: why != null) (
        map (pos: if pos == null then null else above text pos.line) positions
      );
    in
    if found == [ ] then null else builtins.head found;
in
{
  inherit above nearest;
}

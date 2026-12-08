# Settings laid out the way the defaults files lay them out, for the
# why-comments check: each key's expected reason is in
# tests/why-comments/expected.nix.
{
  group = {
    # Its own reason, on
    # two lines.
    commented = true;
    uncommented = 1;

    # A comment a blank line separates from the key below.

    separated = "x";
    #
    # Blank comment lines inside a block are dropped.
    #
    padded = false;
    afterCode = 2; # A trailing comment is not the next key's reason.
    next = 3;
  };

  # The group's reason covers its keys.
  covered = {
    inner = true;
    # A key's own reason wins over the group's.
    own = false;
  };
}

# What the system closure leaves out, because a cold activation build pays
# for it ([ADR 0011](../../docs/adr/0011-build-time.md)).
_: {
  # Package docs are the bulk of a cold build and nobody reads them locally;
  # package man pages stay.
  documentation.enable = false;

  # The uninstaller embeds a fresh nix-darwin system that builds the whole
  # manual even with `documentation.enable` off (WA-002). A wipe and restore
  # is the documented removal path, so the embedded build is not worth it.
  system.tools.darwin-uninstaller.enable = false;
}

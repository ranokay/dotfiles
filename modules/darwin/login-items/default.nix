# Root writes sfltool's dump of the Background Task Management records and
# `mac doctor` only reads it (ADR 0021): as the user, sfltool opens an
# authorization dialog and blocks, and macbar runs doctor every 15 minutes.
# A system daemon runs as root; watching macOS's BTM store directory refreshes
# the dump when login items change. The dump path is policy in vars, shared
# with the expectation doctor uses.
{
  lib,
  vars,
  ...
}:
{
  launchd.daemons.login-items-dump = {
    script = ''
      set -euo pipefail
      dump=${lib.escapeShellArg vars.loginItemsDump}
      dir=${lib.escapeShellArg (builtins.dirOf vars.loginItemsDump)}
      mkdir -p "$dir"
      tmp=$(mktemp "$dir/login-items.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      if ! /usr/bin/sfltool dumpbtm >"$tmp"; then
        printf 'login-items-dump: sfltool dumpbtm failed; kept %s\n' "$dump" >&2
        exit 1
      fi
      chmod 0644 "$tmp"
      mv -f "$tmp" "$dump"
      trap - EXIT
    '';
    serviceConfig = {
      RunAtLoad = true;
      # Background Task Management keeps its store here, so any login item
      # change touches it and triggers a fresh dump.
      WatchPaths = [ "/private/var/db/com.apple.backgroundtaskmanagement" ];
      StandardErrorPath = "/var/log/mac-login-items-dump.log";
    };
  };
}

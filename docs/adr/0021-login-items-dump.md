# Login items dump is written by root, read by doctor

Status: Accepted

## Context

`mac doctor`'s `login` row reports the enabled Background Task Management
records of this user by running `/usr/bin/sfltool dumpbtm`. On macOS 27 that
call as the user opens a SecurityAgent authorization dialog (Touch ID or
password) and blocks until it is answered. macbar runs `mac doctor --json`
every 15 minutes, so the owner gets a Touch ID prompt out of nowhere several
times a day, and when nobody answers the row ends up `unknown`.

Root can run `sfltool dumpbtm` without that dialog. The Background Task
Management store lives under
`/private/var/db/com.apple.backgroundtaskmanagement`, so login item changes
touch that directory and can trigger a refresh.

## Decision

`mac doctor` never runs `sfltool`. A root launchd daemon declared by
`launchd.daemons.login-items-dump` in
`modules/darwin/login-items/default.nix` runs `/usr/bin/sfltool dumpbtm`
and atomically replaces the dump at the path declared by
`vars.loginItemsDump`. It runs at load and whenever
`/private/var/db/com.apple.backgroundtaskmanagement` changes. The script
creates the directory if needed, writes a temporary file in the same
directory, sets it to mode 0644, and moves it into place. If `sfltool` fails,
the previous dump stays and the script exits non-zero with stderr in
`/var/log/mac-login-items-dump.log`, so launchd logs the failure. Mode 0644
matches the store files the dump is derived from on this machine.

`modules/home/mac/default.nix` carries `loginItemsDump` in the expectations
file like `spotlightStatus`, so the writer and `mac doctor` share one path.
Doctor reads that path, parses the same records with the same `awk`, and
reports `unknown login "no login items dump at <path>: mac apply writes it"`
when the file is missing or unreadable. An `awk` failure other than the
no-records exit reports `unknown login "could not parse the login items dump at <path>"`.

To catch a daemon that stopped refreshing the dump, doctor compares the
dump's mtime with the newest `.btm` file under
`/private/var/db/com.apple.backgroundtaskmanagement` using `stat -f %m`. A
newer store file reports `unknown login "login items dump at <path> is older than the Background Task Management store: the login-items-dump daemon has not refreshed it"`.
A missing store directory or one with no `.btm` files skips the comparison,
and a time `stat` cannot read reports `unknown`.
`MAC_LOGIN_ITEMS_DUMP`, `MAC_LOGIN_ITEMS_STORE_DIR` and `MAC_STAT` are the
fixture overrides, honored only with `MAC_FIXTURE=1`. The daemon is declared through
nix-darwin, so the expectations' launchd list already accepts it.

## Alternatives considered

- **Running `sfltool dumpbtm` as the user from doctor.** It opens an
  authorization dialog on every doctor run, and macbar runs doctor every 15
  minutes.
- **Parsing the `.btm` files directly.** The store is an undocumented
  NSKeyedArchiver format whose version already moved from v17 to v18; rule 8
  forbids working around the official tool.
- **A sudoers rule letting the user run `sfltool` without a password.** It
  widens sudo on an agent-driven machine.

## Consequences

Built: `vars.loginItemsDump`, `modules/darwin/login-items/default.nix`, the
`loginItemsDump` field in the expectations, and the `login` doctor row reading
the dump instead of calling `sfltool`. The first `mac apply` installs and
loads the daemon; the next `mac doctor` reads its dump. If the daemon has not
run yet, the row is `unknown` and names the missing dump path. A dump the
daemon stops refreshing is `unknown` once the store is newer. The first
`mac apply` verifies that root runs `sfltool` without the dialog: if root were
prompted too, the dump would never appear and the row would say so.

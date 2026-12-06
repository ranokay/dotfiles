# Spotlight exclusions are activation state, not preferences

Status: Accepted

## Context

`mac doctor` expects Spotlight indexing off for `/nix` and `~/Developer`, and
the row must be definite without `sudo`. `/nix` is a separate APFS volume
(`df -h /nix` shows `/dev/disk4s7`); `~/Developer` is a folder on the data
volume.

`mdutil` sets indexing per volume: `man mdutil` describes `-i on|off` as
setting "the indexing status for the provided volumes". It resolves a path to
its containing volume, so `mdutil -i off ~/Developer` would turn indexing off
for every user file on `/System/Volumes/Data`. A folder needs Spotlight's
privacy list instead: the `Exclusions` array in
`/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist`, which
[Apple's macOS 27 guide](https://support.apple.com/guide/mac-help/prevent-spotlight-searches-specific-folders-mchl1bb43b84/mac)
exposes as System Settings → Spotlight → Search Privacy. `mdutil -P` dumps
this file (`man mdutil`). The plist path and the
`PlistBuddy -c "Add :Exclusions: string …"` / `killall mds` sequence are the
ones in
[sid-valecha's `spotlight-exclude.sh`](https://gist.github.com/sid-valecha/dcceb5a1758e4dbfc8b6d942cde92028)
and
[kdeldycke's `macos-config.sh`](https://github.com/kdeldycke/dotfiles/blob/main/macos-config.sh).
Putting `.metadata_never_index` in a folder stopped working in recent macOS,
and renaming the folder with a `.noindex` suffix would change its path.

The reason to exclude the two paths is the comment on the `spotlight` key in
`modules/home/mac/default.nix`: the store is immutable and huge, and the source tree
is churn, so indexing either buys Spotlight nothing. The cost is that Finder
search, Spotlight and Raycast's file search (Raycast runs on the Spotlight
index) never return anything under `~/Developer`.

The plist route works, not just records. A review claimed that editing
`Exclusions` changed the recorded list without changing indexing; a probe on
2026-12-04, macOS 27.2.1 (26B131), disproved that. One uniquely named file in
`~/Downloads` and one in `~/Developer`, then `mdfind -name <token>`, returned
the Downloads file within 5 s and never returned the Developer file. That
probe — a fresh unique name in each folder, then `mdfind -name <token>` — is
the manual re-check after a major macOS upgrade.

`/nix` is not like the data volume. The Determinate Nix installer mounts the
store with `nobrowse`: `/etc/fstab` lists it alongside
`rw,noatime,noauto,nosuid,owners`, and `mount` prints
`(apfs, local, nosuid, journaled, noatime, nobrowse, protect)`. Spotlight does
not manage `nobrowse` volumes. There is no `/nix/.Spotlight-V100` store, so
`mdutil` has no indexing state to read or set: `mdutil -i off /nix` fails with
`unable to perform operation. (-400) unknown indexing state`, which
[#28](https://github.com/ranokay/dotfiles/issues/28) recorded in
`/var/db/mac/spotlight.json` after activation on `8676d6a`. Spotlight itself
works: `mdfind -onlyin /Applications` returns 72 application bundles, while
`mdfind -onlyin /nix` returns 0.

## Decision

Activation turns indexing off for `/nix` with `mdutil -i off`, except for a
`nobrowse` volume with no `$path/.Spotlight-V100` store: that volume is off by
construction, so activation records `applied` with the detail
`nobrowse mount, no Spotlight store` and never calls `mdutil`. A `nobrowse`
volume that has a store, and a browsable volume, keep the `mdutil -i off` then
`mdutil -s` path. Activation adds
`~/Developer` to the privacy list with `PlistBuddy`, restarting `mds` only when
that list changed. The step runs as root from
`system.activationScripts.postActivation`, is idempotent, and never changes
TCC. It records the measured state and the new system generation in the
root-owned, world-readable status file declared by `vars.spotlightStatus`.
The `spotlight.nix` call site wraps the script with `||`, so an unexpected
non-zero exit prints a warning and activation continues; `mac doctor` reports
a missing or stale status if no valid status file for the running generation
remains.

Activation writes one of three states per path, in status format 2:

- `applied`: activation set the exclusion and read it back (`mdutil -s` for a
  volume, the `Exclusions` array for a folder);
- `not-present`: the path does not exist, so nothing is added and activation
  never creates it;
- `failed`: the change or the read-back failed; the detail names the error.

`mac doctor` reads that file, never `sudo`, and adds two states of its own:
`missing` (no file, or a path the file does not mention) and `stale` (a
generation other than the running one, or a format 1 file). It reports `ok`
only when every expected path is `applied` for the running generation, and
says "verified at last activation (generation N)": the row never claims a live
check. A `not-present` path warns with "create it, or remove it from
`vars.spotlightPaths`"; every other state is `warn` with the recorded detail.

Activation and the tests run the script with the same Nix bash; `/bin/bash`
is 3.2.

[ADR 0012](0012-preferences.md)'s three-file rule owns preference keys. These
exclusions are system state: the paths and status path are machine policy in
`vars`, and `modules/darwin/spotlight/default.nix` plus its `spotlight.sh`
are the one enforcement owner.

## Alternatives considered

- **`.metadata_never_index` in the folder.** No longer works for folders on
  recent macOS.
- **`mdutil -i off ~/Developer`.** Resolves to the data volume and disables
  indexing for all user files.
- **`sudo -n mdutil` from doctor.** Needs a cached credential and reports
  `unknown` without root, so the row stays indefinite.
- **Doctor edits the plist itself.** The file is root-owned and TCC-sensitive;
  doctor must not need `sudo`.
- **A second root launchd job.** Activation already runs as root; a job adds a
  surface for no gain.
- **`mac doctor --live` with an `mdfind` probe.** Adds 5–10 s and is flaky
  while Spotlight indexes; the manual probe after a major upgrade covers it.
- **Create a missing `~/Developer`.** Activation would invent a folder the
  user may have moved on purpose; `not-present` asks instead.

## Consequences

Built: `spotlight.nix`, `spotlight.sh`, the status file from
`vars.spotlightStatus`, the `spotlight` doctor row, `tests/spotlight.sh`,
`tests/spotlight-volumes.sh`, `tests/spotlight-privacy.sh` and their three
flake checks. Changed by [#56](https://github.com/ranokay/dotfiles/issues/56):
status format 2 with `applied` and `not-present` in place of `off` and `on`,
the Nix bash, and the privacy-list fixtures. If TCC denies the
privacy-list read or write, activation records `failed` and doctor warns;
`docs/manual.md` gives the two user remedies (grant the terminal Full Disk
Access and re-apply, or add the folder by hand and re-apply).

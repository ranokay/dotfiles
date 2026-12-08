# `mac` JSON output

`mac status`, `mac diff`, `mac doctor` and `mac updates` accept `--json` and
keep the shapes below; macbar reads them ([ADR 0020](adr/0020-macbar.md)).
Output goes to stdout, one JSON document. Exit codes stay 0 clean, 1 drift or
findings, 2 error, so a consumer reads the document and then honours the exit
code. An error (2) may carry no document; `mac diff` carries one when a
removal set is unknown, and stderr says what failed otherwise.

## status

```json
{
  "host": "string",
  "generation": "string",
  "system": "store path",
  "revision": "commit",
  "revision_dirty": false,
  "commits_behind_head": 0,
  "flake_lock_age_days": 0,
  "dirty_files": 0,
  "free_gib": 0,
  "nix_store": "string",
  "agents": { "claude": "string", "codex": "string", "opencode": "string" }
}
```

`generation` is `unknown` when the running system is not a generation link.
`nix_store` is the space used on the `/nix` volume as `df` reports it, such as
`19.0G`; it is `du -sh /nix/store` only when `/nix` is not a mount point,
and `unknown` when neither answers.
`revision` is the commit the running system was built from, read from its
`darwin-version.json` (`system.configurationRevision`), and `null` when that
system predates the record. `revision_dirty` is `true` when it was built from
a tree with uncommitted changes. `commits_behind_head` counts the commits on
the checkout's HEAD that the running system lacks, without building anything;
it is `null` when `revision` is `null`, is not a commit in the checkout's
history, or the directory is not the repository root. Every commit changes the
system, so a docs-only commit counts too.
`flake_lock_age_days` is the age, in days, of the committer time of the last
commit that touched `flake.lock`: a checkout or `git restore` does not reset
it (a rebase that replays that commit does). It is `0` while `flake.lock` has
uncommitted changes, and `null` when `flake.lock` is missing, git is
unavailable, the directory is not the repository root, or no commit touches
`flake.lock`. `dirty_files` counts the working-tree changes when the directory
is the repository root, and is `0` otherwise.

## diff

```json
{
  "drift": false,
  "cleanup": "zap",
  "casks_to_remove": [],
  "formulae_to_uninstall": [],
  "taps_to_untap": [],
  "app_store_apps_to_uninstall": []
}
```

```json
{
  "drift": true,
  "next": "store path",
  "current": "store path",
  "cleanup": "zap",
  "casks_to_remove": ["font-geist"],
  "formulae_to_uninstall": ["example-formula"],
  "taps_to_untap": ["user/tap"],
  "app_store_apps_to_uninstall": [{ "id": 1234567890, "name": "Example App" }]
}
```

`drift` is true when the built system differs from `/run/current-system`; the
task then exits 1. `cleanup` is the removal mode of the closure the diff
would activate: `none`, `cleanup` or `zap`, or `unknown` when the helper
cannot read the closure (for example no `brew` or `mas`, a failing
`mas list` or dry run, a non-empty cleanup section it does not recognise, or
an unrecognised `activate` script). `casks_to_remove`,
`formulae_to_uninstall` and `taps_to_untap` come from that closure's
`brew bundle cleanup --file=<Brewfile>` dry run; `app_store_apps_to_uninstall`
compares the closure's `mas list` with the Brewfile's `mas` ids. With `zap`
the casks lose their data too; with mode `none` nothing is removed and all
four lists are `[]`.
All lists are reporting only while known: a set the closure cannot answer
for is `null`, never `[]`, and makes the task exit 2.

## doctor

```json
[{ "id": "string", "status": "ok", "detail": "string" }]
```

`status` is one of `ok`, `warn`, `fail` or `unknown`. `unknown` means the
check could not determine the machine state — a missing tool or directory, an
unreadable file, or a state that needs privileges; the detail says why.
Doctor exits 1 when any status is not `ok`, and 2 when it cannot run at all
(for example a missing `~/.config/mac/expected.json`).

The Homebrew rows split reading from removal, mirroring `mac diff`:
`mas` needs `mas` and a working `mas list` even when `homebrew.masApps` is
empty; it is then `ok` ("no App Store apps are declared") or, with
declarations, `ok` when every id appears and `warn` naming each declared app
that is missing, and `unknown` when `mas` cannot be found or `mas list`
fails. Installed apps the declaration does not name stay `mac diff`'s report.
`taps` is `ok` when `/opt/homebrew/Library/Taps` links to the store path
written by the setup script `homebrew.setupScript` names, `warn` when the
link points at another path or the directory holds mutable checkouts, and
`unknown` when the directory is absent or that script cannot be read or
carries no Taps line.

## updates

```json
{
  "prs": [
    {
      "number": 81,
      "title": "string",
      "url": "string",
      "branch": "ci/update-llm-agents",
      "checks": "passing",
      "mergeable": true
    }
  ],
  "commits_behind_main": 0
}
```

`prs` lists the open pull requests from the update workflows' `ci/update-*`
branches ([ADR 0005](adr/0005-updates.md)), oldest first. `checks` is
`failing` when any check failed, `pending` while one is still running or
none has reported, and `passing` otherwise. `mergeable` is `null` while GitHub
is still computing it. `commits_behind_main` is how many of GitHub's `main`
commits the running system's `revision` (see status) lacks, counted by
GitHub's compare API, so nothing is fetched into the checkout. It is `null`
when the running system has no recorded revision or GitHub does not know the
commit. `mac updates` is the only `mac` command that uses the network: offline,
signed out of `gh`, or with an origin outside GitHub, both values are `null`
and the task exits 2. It exits 1 when a PR is open or `main` is ahead, and 0
otherwise.

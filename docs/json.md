# `mac` JSON output

`mac status`, `mac diff`, `mac doctor`, `mac updates` and `mac inventory`
accept `--json` and keep the shapes below; macbar reads them
([ADR 0020](adr/0020-macbar.md)). Output goes to stdout, one JSON document.
Exit codes stay 0 clean, 1 drift or findings, 2 error, so a consumer reads
the document and then honours the exit code. An error (2) may carry no
document; `mac diff` carries one when a removal set is unknown, and stderr
says what failed otherwise.

Each shape is a JSON Schema in [`schemas/`](schemas/), and the flake's
`json-schemas` check validates real output and every example below against
them:

| Command     | Schema                                                   |
| ----------- | -------------------------------------------------------- |
| `status`    | [`status.schema.json`](schemas/status.schema.json)       |
| `diff`      | [`diff.schema.json`](schemas/diff.schema.json)           |
| `doctor`    | [`doctor.schema.json`](schemas/doctor.schema.json)       |
| `updates`   | [`updates.schema.json`](schemas/updates.schema.json)     |
| `inventory` | [`inventory.schema.json`](schemas/inventory.schema.json) |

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
  "input_age_days": { "nixpkgs": 0 },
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
`flake.lock`. `input_age_days` maps each direct input of the flake to the
age, in days, of its pinned revision: since upstream committed it
(`lastModified` in `flake.lock`), clamped at `0`. An input whose upstream is
quiet reads old although it is current, so the field reports and nothing
grades it. An input that follows another, or whose node records no
`lastModified`, is left out; the field is `null` under the same conditions as
`flake_lock_age_days` and when `flake.lock` cannot be read.
`dirty_files` counts the working-tree changes when the directory is the
repository root, and is `0` otherwise.

## diff

```json
{
  "drift": false,
  "cleanup": "zap",
  "casks_to_remove": [],
  "casks_to_upgrade": [],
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
  "casks_to_upgrade": [
    { "cask": "example-app", "installed": "1.0", "pinned": "1.1" }
  ],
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

`casks_to_upgrade` lists the declared casks `brew bundle` would upgrade when
it activates that closure: an installed cask whose version in the closure's
pinned taps differs from the newest one in the Caskroom. It follows
`brew outdated --cask` without `--greedy`: a `:latest` cask is skipped, and a
cask that updates itself counts only while its app reports an older version.
`installed` is the Caskroom's record, as `brew outdated` shows it. It is `[]`
for a closure that
runs `brew bundle --no-upgrade`, and `null` when the closure's Brewfile or
pinned taps cannot be read. Upgrades are information, not a safety question:
an unknown set never turns the exit into 2, and the exit stays the drift's.
App Store apps upgrade through `mas` in the same step and are not listed.

## doctor

```json
[{ "id": "string", "status": "ok", "detail": "string" }]
```

A row's `status` grades what it found: `fail` means broken now or a state
`mac apply` refuses: a broken app bundle or shell file, an unreachable Nix
store or daemon, under 10 GiB free, no `brew`, no `mas` where the running
generation names one, a declared cask or App Store app missing, mutable tap
checkouts, commits that cannot be signed, or a declared firewall that is off.
`warn` is drift or clutter that `mac apply` or `mac clean` fixes. `unknown`
means the check could not determine the machine state — a missing tool or
directory, an unreadable file, or a state that needs privileges; the detail
says why. Doctor exits 1 when any status is not `ok`, and 2 when it cannot run
at all (for example a missing `~/.config/mac/expected.json`).

The Homebrew rows split reading from removal, mirroring `mac diff`:
`mas` needs `mas` and a working `mas list` even when `homebrew.masApps` is
empty; it is then `ok` ("no App Store apps are declared") or, with
declarations, `ok` when every id appears and `fail` naming each declared app
that is missing, `fail` when the `mas` the running generation names is
missing, and `unknown` when the generation names none or `mas list` fails.
`brew` fails when `brew` or a declared cask is missing and warns on formula
leaves, which `mac apply` uninstalls under `zap` cleanup. Installed apps the declaration does not name stay `mac diff`'s report.
`taps` is `ok` when `/opt/homebrew/Library/Taps` links to the store path
written by the setup script `homebrew.setupScript` names, `warn` when the
link points at another path, `fail` when the directory holds mutable
checkouts, and
`unknown` when the directory is absent or that script cannot be read or
carries no Taps line.

A row may also carry `items` so a reader lists them without parsing `detail`:
the undeclared apps for `apps`, the login items for `login`. `apps` looks at
the top-level bundles in `/Applications` and `~/Applications`: each must come
from a declared cask (an app or suite artifact, an uninstall delete path, or
the bundle ID its uninstall quits), carry an App Store receipt, be Apple's (a
`com.apple.` bundle ID), or be named in `modules/home/mac/manual-apps.nix`. It
is `warn` with the others in `items`, and also when a listed name is not
installed (a Finder alias counts), which only `detail` names, and `unknown`
when `brew` or its cask JSON cannot be read. `login` reports, from the root-written
login items dump at `vars.loginItemsDump`, the apps of this user that macOS
lets start at login or run in the background, as `items`; it is `ok` whatever
they are, `warn` when an enabled one's app is gone, and `unknown` when the
dump is missing or unreadable (`no login items dump at <path>: mac apply writes it`),
cannot be parsed (`could not parse the login items dump at <path>`), is more
than a day old
(`login items dump at <path> is more than a day old: the login-items-dump daemon has not refreshed it`),
or holds no records for this user. A daemon refreshes the dump every hour, so a
change in System Settings can take that long to show.

`session` covers the settings macOS reads only at login, the pairs
`modules/home/mac/at-login.nix` lists (`atLogin` in the expectations'
`defaults`). `mac apply` records each one an activation changed in
`~/.local/state/mac/logout-pending`. The row is `warn` naming them while that
record is newer than this login session (the start of the user's
`loginwindow`), `ok` when there is no record or a login has happened since,
and `unknown`, naming which, when the record cannot be read or has no stamp, or the session start cannot be read.

`agents` compares what the agents keep for themselves with the MCP servers
`programs.mcp` declares. It is `warn` when `~/.claude.json`,
`~/.claude/settings.json`, `~/.codex/config.toml` or OpenCode's
`opencode.json` is a symlink, when Claude Code's user scope or
`opencode.json` declares a declared server again, or when a file an MCP
server reads its secret from is not an absolute path, missing, a symlink,
not a regular file, unreadable, or readable beyond its owner; doctor reads only that file's
mode. It is `unknown` when a config is unreadable, not JSON, or keeps its
servers in something other than an object, or a secret file's directory
cannot be searched; a `warn` lists those after `cannot tell:`.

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
  "commits_behind_main": 0,
  "checkout_behind_main": 0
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
commit. `checkout_behind_main` counts the same way for the checkout's `HEAD`:
how many commits `mac apply --pull` would bring in; it is `null` when GitHub
does not know `HEAD`, such as an unpushed local commit. `mac updates` is the
only `mac` command that uses the network: offline, signed out of `gh`, or with
an origin outside GitHub, all three values are `null` and the task exits 2. It
exits 1 when a PR is open or `main` is ahead of the running system or the
checkout, and 0 otherwise.

## inventory

```json
{
  "version": 1,
  "apps": [
    {
      "name": "warp",
      "title": "Warp",
      "id": null,
      "kind": "app",
      "source": "cask",
      "scope": "system",
      "version": "string",
      "description": "Rust-based terminal",
      "file": "modules/darwin/homebrew.nix",
      "via": null,
      "line": 104
    }
  ],
  "settings": [
    {
      "option": "system.defaults.dock.autohide",
      "scope": "system",
      "area": "Dock",
      "label": "autohide",
      "description": "string",
      "value": true,
      "writes": [
        {
          "domain": "com.apple.dock",
          "key": "autohide",
          "value": "1",
          "byHost": false
        }
      ],
      "why": "string",
      "file": "modules/darwin/defaults/system.nix",
      "line": 30
    }
  ],
  "agents": [
    {
      "name": "claude-code",
      "version": "string",
      "source": "llm-agents",
      "description": "string",
      "mcp": true,
      "file": "modules/home/agents/claude.nix",
      "via": null,
      "line": null
    }
  ],
  "mcpServers": [
    {
      "name": "string",
      "transport": "stdio",
      "agents": ["claude-code"],
      "file": "string",
      "via": null,
      "line": null
    }
  ],
  "services": [
    {
      "label": "sh.atuin.daemon",
      "scope": null,
      "declared": false,
      "reason": "string",
      "file": "modules/home/mac/launchd-exceptions.nix",
      "via": null,
      "line": 17
    }
  ]
}
```

The document is `~/.config/mac/inventory.json`, which Home Manager writes from
the evaluated configuration at build time, so it describes the applied
generation. `version` changes only when a field changes meaning.

Every item names where it is declared: `file` is a path relative to the
repository, `line` the line when it is known, and `via` the flake input whose
module adds the item when no file of this repository does (Home Manager adds
`git` for `programs.git`, nix-darwin adds `zsh`). Neither is ever a store
path.

`apps` holds casks, App Store apps (`id` is the store id), the user's and the
system's Nix packages, fonts, and the hand-installed binaries and apps
`mac doctor` allows. `source` is the owner from
[ADR 0001](adr/0001-nix-first-ownership.md): `cask`, `app-store`, `manual` (a
binary or app installed by hand), `release` (a pinned release binary in
`packages/`), `dotfiles` (built in this repository), or the input whose
package set holds the package's expression, such as `nixpkgs`, `llm-agents`
or `nix-darwin`; `unknown` when the package records no source position. A
cask's `title`, `description` and `version` come from its file in the pinned
tap, a package's from its `meta`.

`settings` holds every setting in the three defaults files (AGENTS.md rule 4).
`option` is the option path, `scope` says whether the system or the user
module declares it, and `value` is the value as written. `writes` are the
`defaults` keys it sets, in the form `mac doctor`'s defaults rows compare:
values as `defaults read` prints them, empty when activation applies the
setting another way (the firewall, or a nix-plist-manager setting that runs a
command). `description` is nix-darwin's option description, `null` for a
nix-plist-manager setting, whose `area` and `label` follow System Settings
instead. `why` is the comment block on the lines directly above the setting,
or above the nearest enclosing attribute set; the `settings-why` check fails
on any setting without one.

`agents` are the programs Home Manager enables that take MCP servers; `mcp`
says whether each gets the shared servers. `mcpServers` are the servers
declared in `programs.mcp`, with the agents that receive them; their command,
environment and headers are left out because they may hold secrets.

`services` are the launchd jobs doctor accepts: those the configuration
declares (`declared` true, `scope` `system` or `user`, `reason` null) and
those listed in `modules/home/mac/launchd-exceptions.nix` with their reason.

`mac inventory` without `--json` prints each section's total, then its count
by source (apps), area (settings) or whether declared (services), and exits
0; it exits 2 when the file is missing or another version.

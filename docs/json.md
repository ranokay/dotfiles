# `mac` JSON output

`mac status`, `mac diff` and `mac doctor` accept `--json` and keep the shapes
below; the future GUI reads them (ADR 0010). Output goes to stdout, one JSON
document. Exit codes stay 0 clean, 1 drift or findings, 2 error, so a consumer
reads the document and then honours the exit code. An error (2) may carry no
document; stderr says what failed.

## status

```json
{
  "host": "string",
  "generation": "string",
  "system": "store path",
  "flake_lock_age_days": 0,
  "dirty_files": 0,
  "free_gib": 0,
  "nix_store": "string",
  "agents": { "claude": "string", "codex": "string", "opencode": "string" }
}
```

`generation` is `unknown` when the running system is not a generation link.
`flake_lock_age_days` is `null` when `flake.lock` is missing.

## diff

```json
{ "drift": false, "cleanup": "zap", "casks_to_remove": [], "app_store_apps_to_uninstall": [] }
```

```json
{ "drift": true, "next": "store path", "current": "store path", "cleanup": "zap", "casks_to_remove": ["font-geist"], "app_store_apps_to_uninstall": [{ "id": 1234567890, "name": "Example App" }] }
```

`drift` is true when the built system differs from `/run/current-system`; the
task then exits 1. `cleanup` is the next activation's
`homebrew.onActivation.cleanup`. `casks_to_remove` lists installed casks that
the flake's `homebrew.casks` does not declare, read from the generated
expectations; when `cleanup` is `"zap"` they are removed with their data.
`app_store_apps_to_uninstall` lists `mas list` ids that `homebrew.masApps`
does not declare, which cleanup uninstalls while at least one is declared;
when `masApps` is empty, Homebrew skips App Store cleanup and this is `[]`.
Both are reporting only: they do not affect `drift` or the exit code.
`casks_to_remove` is `null` when
`/opt/homebrew/bin/brew` is missing; `app_store_apps_to_uninstall` is `null`
when `masApps` is non-empty and brew, `mas` or its `mas list` is unavailable.

## doctor

```json
[
  { "id": "string", "status": "ok", "detail": "string" }
]
```

`status` is one of `ok`, `warn`, `fail` or `unknown`. `unknown` means the check
could not read the machine state without privileges; the detail says why.
Doctor exits 1 when any status is not `ok`, and 2 when it cannot run at all
(for example a missing `~/.config/mac/expected.json`).

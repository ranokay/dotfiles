# App state is rebuilt by hand, never snapshotted

Status: Accepted

## Context

Some state is only reachable through apps: TCC grants, sign-ins, licences,
App Store installs and window state. Snapshot tools promise a restore, but
they reproduce undeclared, unversioned state and hide what the flake does not
own.

## Decision

Text configuration the flake owns comes from Home Manager. Opaque app state
is set up again
by hand through `docs/manual.md` after a restore. No snapshot or state-capture
tool is used, and app-owned mutable files stay mutable rather than being
copied into the repository.

## Alternatives considered

- **AppStateSaver.** Reintroduces undeclared state and asks for trust in an
  opaque snapshot.
- **Time Machine or a full-disk clone.** The disk is 500 GB, data lives in
  Mega and configuration in git.
- **Copying app state into Home Manager.** Clobbers state the apps own
  ([ADR 0002](0002-agent-configuration-ownership.md)).

## Consequences

Built: `docs/manual.md` and `docs/runbook.md` define the manual path, and
agent mutable state is preserved per ADR 0002. The cost is a longer restore,
which is accepted.

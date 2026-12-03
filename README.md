# dotfiles

One Mac, declared in Nix. `nix-darwin` + `home-manager` on `nixpkgs-unstable`,
pinned by `flake.lock`, with Homebrew reduced to a cask runner.

```sh
mac status          # what is running
mac diff            # what would change
mac apply           # build and activate
mac doctor          # what Nix cannot see
```

Architecture decisions: [docs/adr/](docs/adr/) — each records context, the
decision, rejected alternatives and consequences; a decision that is not built
yet links the issue that lands it.
Restoring a wiped Mac: [docs/runbook.md](docs/runbook.md).
Things only a human can do: [docs/manual.md](docs/manual.md).

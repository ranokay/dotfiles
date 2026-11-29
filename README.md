# dotfiles

One Mac, declared in Nix. `nix-darwin` + `home-manager` on `nixpkgs-unstable`,
pinned by `flake.lock`, with Homebrew reduced to a cask runner.

```sh
mac status          # what is running
mac diff            # what would change
mac apply           # build and activate
mac doctor          # what Nix cannot see
```

Design and migration: [docs/plan.md](docs/plan.md).
Restoring a wiped Mac: [docs/runbook.md](docs/runbook.md).
Things only a human can do: [docs/manual.md](docs/manual.md).

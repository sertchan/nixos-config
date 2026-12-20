# rust/repo

```nix
./lint.rs       # nixos-lint: source checks, commitlint, pre-push, outdated, install-hooks, rust-fmt and rust-clippy
./fmt.rs        # nix fmt wrapper around treefmt with pinned formatter path
./pre-commit.rs # staged-file git hook (alejandra, statix, deadnix, stylua, rustfmt, nixos-lint, gitleaks)
./commit-msg.rs # git hook checking new commit subjects through nixos-lint
./pre-push.rs   # git hook verifying gpg signatures, linear history and subjects before push
```

built by `nix/flake/hooks.nix` and `nix/flake/fmt.nix`

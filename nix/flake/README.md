# nix/flake

```text
./checks.nix   # all nix flake check gates (clippy, unit tests, lint, secrets, host tests)
./fmt.nix      # treefmt wrapper used by nix fmt
./hooks.nix    # nixos-lint plus Rust pre-commit, commit-msg and pre-push hooks
./rust.nix     # shared Edition 2024 Rust builder, clippy flags and libnixos_json
./shell.nix    # nix develop environment that installs all three git hooks
./statix.toml  # statix configuration
./treefmt.toml # alejandra, stylua and rustfmt formatter rules
```

All build, lint and formatting plumbing for the flake lives here rather than in the repository root

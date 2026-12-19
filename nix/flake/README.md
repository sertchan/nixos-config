# nix/flake

```nix
./checks.nix   # everything nix flake check runs
./fmt.nix      # treefmt wrapper for nix fmt
./hooks.nix    # nixos-lint and the three git hooks
./rust.nix     # shared rust builder, clippy flags and json lib
./shell.nix    # dev shell, links git hooks on entry
./statix.toml  # statix config
./treefmt.toml # alejandra, stylua and rustfmt settings
```

kept out of the root so the top level stays quiet

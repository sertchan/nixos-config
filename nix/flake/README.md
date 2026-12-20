# nix/flake

```nix
./apps.nix     # nix run workflow commands (build, check, fhs, history, lint, outdated, repl, upgrade, why)
./checks.nix   # everything nix flake check runs
./fmt.nix      # treefmt wrapper for nix fmt
./hooks.nix    # nixos-lint and the three git hooks
./modules.nix  # reusable nixosModules exported for external flakes
./packages.nix # flake packages (nixos-lint and nixos-task)
./rust.nix     # shared rust builder, clippy flags and json lib
./shell.nix    # dev shell, links git hooks on entry
./statix.toml  # statix config
./treefmt.toml # alejandra, stylua and rustfmt settings
./typos.toml   # typos spellcheck exclusions and word allowlist
```

kept out of the root so the top level stays quiet

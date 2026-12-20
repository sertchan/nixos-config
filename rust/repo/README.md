# rust/repo

```nix
./lint          # Source, commit, dependency and Rust checks
./eval-stats.rs # Measures Nix eval time/memory and compares two stats JSON files
./fmt.rs        # nix fmt wrapper around treefmt with pinned formatters
./task.rs       # nixos-task runner behind nix run workflow apps
./pre-commit.rs # Staged-file git hook (formatters, statix, deadnix, lint, typos, gitleaks)
./commit-msg.rs # Git hook checking commit subjects through nixos-lint
./pre-push.rs   # Git hook verifying GPG signatures, linear history and subjects before push
```

Built by the flake hooks, packages, and formatter modules under `nix/flake/`.

- [nixos-lint](lint/) checks source files, Git history, Rust source coverage, and the age of locked inputs. The Git hooks and flake checks use the same binary.
- `eval-stats.rs` runs `nix eval` with `NIX_SHOW_STATS=1` to print wall time, CPU time, GC fraction, heap size, and thunk counts, or compares two saved JSON snapshots (`eval-stats compare before.json after.json`).
- `task.rs` backs the `nix run` workflow apps (build, check, history, outdated, repl, upgrade).

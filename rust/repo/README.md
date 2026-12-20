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

## Evaluation regressions

Run `nix run .#eval-stats -- check` at the repository root to compare the current working tree with the local HEAD commit. To compare other revisions or hosts, pass two flake attributes ending in `.drvPath`, baseline first.

The check alternates three uncached evaluations of each version. It compares medians and exits with an error if CPU time rises by more than 20%, total allocated bytes by more than 10%, or thunk count by more than 10%. Missing or invalid measurements also fail the check. Run this separately from parallel builds to reduce timing noise.

After `nix develop` installs the hooks, each fast-forward update to an existing `origin/main` compares the two commit IDs supplied by Git. The hook appends a Unix timestamp, both IDs, exit status, and the measured medians to `$(git rev-parse --git-path nixos-eval-history.log)`. Entries describe push attempts. A performance warning leaves the push decision to the existing Git checks. Run `nix run .#eval-stats -- check-revisions <base> <head>` with two full commit IDs to repeat a comparison.

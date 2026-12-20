# rust/repo

```nix
./lint.rs       # nixos-lint: source rules, commitlint, pre-push, outdated, Rust checks
./eval-stats.rs # Measures Nix eval time/memory and compares two stats JSON files
./fmt.rs        # nix fmt wrapper around treefmt with pinned formatters
./task.rs       # nixos-task runner behind nix run workflow apps
./pre-commit.rs # Staged-file git hook (formatters, statix, deadnix, lint, typos, gitleaks)
./commit-msg.rs # Git hook checking commit subjects through nixos-lint
./pre-push.rs   # Git hook verifying GPG signatures, linear history and subjects before push
```

Built by the flake hooks, packages, and formatter modules under `nix/flake/`.

- `lint.rs` enforces all repo rules in one binary: no comments in code, no shell/C/awk/jq scripts, no allow or expect attributes, no work markers, LF endings, single final newline, lowercase `<scope>: <summary>` commit subjects (72 char cap, no body), linear GPG-signed history, Clippy inventory coverage, and `flake.lock` staleness checks.
- `eval-stats.rs` runs `nix eval` with `NIX_SHOW_STATS=1` to print wall time, CPU time, GC fraction, heap size, and thunk counts, or compares two saved JSON snapshots (`eval-stats compare before.json after.json`).
- `task.rs` backs the `nix run` workflow apps (build, check, history, outdated, repl, upgrade).

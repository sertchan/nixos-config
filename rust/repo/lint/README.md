# nixos-lint

`main.rs` dispatches commands and prints findings with the same format and exit codes across checks.

- `sources.rs` walks the source tree and checks file types, size, comments, lint suppressions, and whitespace.
- `commits.rs` validates commit subjects, scopes, and message bodies.
- `git.rs` checks signatures, commit ranges, and fast-forward updates before a push. For updates to `origin/main` it then records the evaluation comparison in the local Git directory.
- `hooks.rs` installs and updates Git hook symlinks.
- `lockfile.rs` checks the age of inputs in `flake.lock`.
- `rust.rs` checks the Rust source inventory and runs rustfmt and Clippy.

Register new modules in `main.rs` and `lintModules` in `nix/flake/rust.nix`. The build, tests, and Clippy inventory share that list. Clippy checks these modules through the binary entry point.

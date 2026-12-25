# nix/flake

```nix
./apps.nix     # nix run workflow commands
./checks.nix   # Flake checks for code, hosts and services
./dns-vm.nix   # Offline DNS forwarding and blocklist tests
./fmt.nix      # treefmt wrapper for nix fmt
./hooks.nix    # nixos-lint and git hook binaries
./modules.nix  # Exported nixosModules for external flakes
./networking-vm.nix # Boot and restart tests for networking services
./packages.nix # Flake packages (lint, task, eval-stats)
./rust.nix     # Shared Rust builder, clippy rules and JSON lib
./shell.nix    # Dev shell that installs git hooks on entry
./statix.toml  # statix lint rules
./treefmt.toml # alejandra, stylua, rustfmt and taplo config
./typos.toml   # Spellcheck ignore paths and word allowlist
```

These files live here instead of the repo root so the top directory stays clean.

## What each file does

- `apps.nix` exposes `nix run .#<name>` helpers: build, check, eval-stats, fhs (a temporary FHS shell for unpatched binaries), history, lint, outdated, repl, upgrade, and why (closure inspector with nix-tree).
- `checks.nix` runs formatting (Nix, Lua, Rust, TOML), statix, deadnix, typos, gitleaks, nixos-lint, Clippy, every Rust unit test, pure Nix unit tests with deepdiff, evaluation warnings across every host, static port collision checks, a synthetic headless cloud VPS test, an external `nixosModules` consumer test, and per-host tests for Niri, zapret, reality-proxy, and signed-upgrade.
- `dns-vm.nix` boots an isolated guest with a local Unbound zone and a one-domain blocklist. It checks that Pi-hole filters a record that Unbound serves, then repeats queries through systemd-resolved after a restart. The guest supplies local data for Gravity's network probe and vendor download.
- `networking-vm.nix` boots an isolated NixOS guest. It checks the upload and download rates, stops and starts traffic shaping, and verifies that sing-box listens again with the same public key after restarting both units. Run it with `nix build --no-link -L .#checks.x86_64-linux.networking-vm` on a KVM host.
- `fmt.nix` builds a Rust wrapper around treefmt with alejandra, stylua, rustfmt, and taplo baked into its PATH.
- `hooks.nix` compiles nixos-lint plus the pre-commit, commit-msg, and pre-push Git hooks from `rust/repo`.
- `modules.nix` exports 13 standalone modules plus `default` so another flake can import services or profiles without pulling host files.
- `packages.nix` builds nixos-lint, nixos-task, and nixos-eval-stats.
- `rust.nix` builds every std-only Edition 2024 Rust binary with overflow checks, thin LTO, and strict Clippy flags. It filters each binary with `lib.fileset.toSource` so editing one Rust file or a README does not rebuild unrelated tools.
- `shell.nix` creates a lightweight `mkShellNoCC` dev shell with all linters, formatters, sops, age, and automatic Git hook installation, and silences noisy Direnv output.

## ARM checks

The Nix unit tests evaluate an AArch64 NixOS system using the exported modules. On x86-64, `nix build --no-link -L .#checks.x86_64-linux.aarch64-rust` cross-compiles the Rust test binaries and runs them under QEMU user emulation. The check shares the Clippy source inventory. Run `nix flake check --all-systems --no-build` to evaluate both platforms without building the entire ARM system.

# rust

```nix
./lib            # Std-only RFC 8259 JSON parser and encoder
./desktop        # Wallpaper rotation daemon and Wofi toggle helper
./networking     # Helpers for Pi-hole, Reality proxy, traffic shaping and zapret
./repo           # nixos-lint, nixos-task, eval-stats, fmt wrapper and git hooks
./signed-upgrade # GPG-verified system upgrade runner and test harness
./stella         # Hardware telemetry exporters (NVMe, perf, RAPL, turbostat)
```

`nix/flake/rust.nix` compiles each tool with full optimization, takes warnings as errors, symbol stripping, overflow checks, and thin LTO, and `nix flake check` runs unit tests plus strict Clippy on every Rust file.

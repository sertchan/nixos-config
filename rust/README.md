# rust

```text
./lib            # shared std-only JSON parser and encoder (libnixos_json.rlib)
./desktop        # session helpers (wallpaper-daemon, wofi-toggle)
./networking     # helpers for pihole, reality-proxy, traffic-shaping and zapret
./signed-upgrade # verified system upgrade runner and multi-call test harness
./stella         # hardware counter exporters (nvme, perf, rapl, turbostat)
./repo           # nixos-lint, treefmt wrapper and git hooks (pre-commit, commit-msg, pre-push)
```

Every file is Rust Edition 2024 with `#![forbid(unsafe_code)]` and zero external crates. All binaries build through `nix/flake/rust.nix` with thin LTO, overflow checks and full Clippy gating

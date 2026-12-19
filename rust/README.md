# rust

```nix
./lib            # small std-only json parser and encoder
./desktop        # wallpaper daemon and wofi toggle
./networking     # helpers for pihole, reality-proxy, traffic-shaping and zapret
./signed-upgrade # upgrade runner and its test harness
./stella         # hardware counter exporters (nvme, perf, rapl, turbostat)
./repo           # nixos-lint, fmt wrapper and git hooks
```

all helper binaries live here instead of shell scripts. std only, no external crates, built via `nix/flake/rust.nix`

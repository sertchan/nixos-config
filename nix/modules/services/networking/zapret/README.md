# nix/modules/services/networking/zapret

```nix
./default.nix           # Wires all zapret pieces together
./service.nix           # zapret user, nfqws2@default queue and firewall rules
./profiles.nix          # IPv4 and IPv6 HTTP/HTTPS autodetect strategy profiles
./shared.nix            # Shared paths, marks, TTL options and hardening presets
./per-network-state.nix # NetworkManager hook and per-network hostlist switcher
./cleanup.nix           # Daily timer pruning old domains and idle networks
./tcp-split.nix         # Second nfqws2@split queue for TCP multisplit
./stella.nix            # Third nfqws2@stella queue for stella-dpi group traffic
./checks.nix            # Build-time nftables and Lua strategy self-test
./lua                   # Custom nfqws2 Lua strategy and unit test script
```

Bypasses ISP SNI/HTTP DPI by queueing only the first outbound packets of a connection through nfqws2 in userspace.

## How the three queues and state work

- `service.nix` creates the dedicated zapret user (with only CAP_NET_ADMIN and CAP_NET_RAW) and runs `nfqws2@default` for normal autodetected DPI traffic.
- `tcp-split.nix` runs `nfqws2@split` to split initial HTTP and TLS ClientHello payloads across multiple TCP segments.
- `stella.nix` runs `nfqws2@stella` exclusively for processes in the stella-dpi group so Stella scans use a clean, isolated DPI path.
- `per-network-state.nix` hooks NetworkManager via `rust/networking/zapret/` so each Wi-Fi network UUID gets its own autohostlist directory under `/var/lib/zapret` and switching networks swaps the `current/` symlink atomically.
- `cleanup.nix` runs `rust/networking/zapret/cleanup.rs` to prune stale hostlist entries, trim debug logs, and remove unused network folders.
- `checks.nix` runs the Lua strategy tests (`lua/strategy-test.lua`) and validates nftables rules during `nix flake check`.

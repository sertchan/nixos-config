# nix/modules/services/networking/pihole

```nix
./default.nix  # Wires the four Pi-hole files together
./service.nix  # Options, pihole-ftl, pihole-web and systemd hardening
./unbound.nix  # Local recursive cache forwarding over DNS-over-TLS
./resolver.nix # Points systemd-resolved at local pihole-ftl
./gravity.nix  # Blocklist sync, daily gravity timer and local list watcher
```

## How DNS flows on this machine

Every app asks systemd-resolved, which `resolver.nix` points at local Pi-hole FTL on 127.0.0.1:53 (with DNS-over-TLS off on that local hop, overriding `core/networking.nix` nameservers).

Pi-hole filters domains against blocklists and forwards allowed queries to local Unbound on 127.0.0.1:5335.

`unbound.nix` validates DNSSEC, serves from cache, saves and reloads its cache across restarts via `rust/networking/pihole/cache.rs`, and forwards upstream over encrypted DNS-over-TLS (port 853).

`gravity.nix` syncs declared blocklists and local Stella adblock files into Pi-hole's local REST API using `rust/networking/pihole/lists.rs` and refreshes gravity daily via `rust/networking/pihole/gravity.rs`. A systemd path unit also watches the local list directory so edits apply right away.

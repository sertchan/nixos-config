# rust/networking

```text
./pihole             # Unbound cache save/load, gravity refresh and Pi-hole REST list sync
./reality-proxy      # Reality key generation and one-shot LAN profile/QR server
./traffic-shaping.rs # tc qdisc setup for TBF + fq uplink shaping
./zapret             # NetworkManager dispatcher, per-network folder selector and aged cleanup
```

These binaries are invoked directly by systemd units and CLI wrappers defined under `nix/modules/services/networking/`

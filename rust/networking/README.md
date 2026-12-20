# rust/networking

```nix
./pihole             # Unbound cache save/load, gravity refresh and REST list sync
./reality-proxy      # Key generator, LAN QR profile server and config verifier
./traffic-shaping.rs # Applies tc TBF + FQ qdisc rules on the uplink interface
./zapret             # NetworkManager dispatcher, per-network picker and cleanup
```

Wired into the systemd services under `nix/modules/services/networking`.

## `traffic-shaping.rs`

Reads interface name, rate, burst, and peak values baked in at compile time and replaces the root qdisc on the uplink with TBF + FQ using `tc`. Runs as a systemd DynamicUser with CAP_NET_ADMIN and AF_NETLINK.

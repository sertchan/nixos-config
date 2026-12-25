# rust/networking

```nix
./pihole             # Unbound cache save/load, gravity refresh and REST list sync
./reality-proxy      # Key generator, LAN QR profile server and config verifier
./traffic-shaping.rs # Applies tc upload (TBF + FQ) and download (CAKE) rules
./zapret             # NetworkManager dispatcher, per-network picker and cleanup
```

Wired into the systemd services under `nix/modules/services/networking`.

## `traffic-shaping.rs`

Reads interface name, rate, burst, and peak values baked in at compile time and replaces the root qdisc on the uplink with TBF + FQ using `tc`. When a download rate is set, it creates the `ifb-download` device, limits it with CAKE and redirects received packets through it. The redirect comes last, so a failed step leaves downloads unshaped instead of blocked. Runs as a systemd DynamicUser with CAP_NET_ADMIN and AF_NETLINK.

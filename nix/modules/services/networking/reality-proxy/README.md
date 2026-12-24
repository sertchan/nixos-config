# nix/modules/services/networking/reality-proxy

```nix
./default.nix    # Wires every reality-proxy piece together
./service.nix    # Options, sing-box unit hardening and nftables redirect
./shared.nix     # Sing-box server and client config generators
./keys.nix       # Generates Reality keypair, short ID and client UUIDs
./nginx.nix      # Optional local fallback website with Let's Encrypt TLS
./host-proxy.nix # Loopback nginx proxy for devices that redirect unknown hostnames
./share-link.nix # Installs sudo reality-link QR code share command
./checks.nix     # Build-time sing-box config and forward policy verifier
./site           # Static fallback HTML page served by Nginx
```

Runs a personal sing-box VLESS + Reality proxy server so phones and tablets can tunnel back through this machine (and reach local Pi-hole, T3 Code or the router page over private tunnel IPs).

## How the pieces fit

- `keys.nix` runs a oneshot Rust tool (`rust/networking/reality-proxy/keys.rs`) on first start to generate the X25519 Reality keypair, short ID, and per-user UUIDs into `/var/lib/sing-box-reality` so no secret ever touches `/nix/store`.
- `service.nix` runs sing-box locked down with systemd sandboxing (OOMScoreAdjust -500), routes client DNS to Pi-hole and handshake probes to Unbound, and sets up local forwards (private tunnel IPs like 10.53.0.80 for Pi-hole, 10.53.0.81 for T3 Code and 10.53.0.82 for the router, with restricted forwards limited to listed clients and required for any target outside this machine). Each forward also answers on port 80 at `<name>.home`, so clients can open `cudy.home` or `valetudo.home` instead of the tunnel IP. The `hostnames` option changes those names.
- `shared.nix` makes each client ask Pi-hole about a name before it opens a connection. A blocked name gets NXDOMAIN at once, so it never becomes a failed connection in the client log. Every other name gets a FakeIP address, and also does when Pi-hole does not answer within three seconds. Import the profile again on each device after changing the client settings.
- `nginx.nix` serves the fallback page over loopback TLS on port 8443 by default. It uses port 80 for ACME validation. The page title and window header show the public endpoint unless you set `modules.services.realityProxy.website.title`.
- `host-proxy.nix` gives each forward with a `proxyPort` a loopback nginx server that sends the target IP as the Host header. The Cudy router needs it, because it redirects every other name to cudy.net.
- `share-link.nix` installs `reality-link` (`rust/networking/reality-proxy/reality-link.rs`), a one-shot LAN HTTP and terminal QR server for importing profiles on phones and tablets.
- `checks.nix` validates the generated sing-box config and forward rules at build time using `rust/networking/reality-proxy/harness.rs`.

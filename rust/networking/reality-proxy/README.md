# rust/networking/reality-proxy

```nix
./keys.rs         # Creates Reality X25519 keypair, short ID and client UUIDs on first start
./reality-link.rs # One-shot LAN HTTP + terminal QR code server for phone/tablet import
./harness.rs      # Build-time sing-box config and forward policy verifier
```

Called by `nix/modules/services/networking/reality-proxy`:

- `keys.rs` writes missing keys with 0600 permissions under `/var/lib/sing-box-reality` without overwriting existing client UUIDs.
- `reality-link.rs` renders a client's `vless://` link and sing-box JSON profile, binds a short-lived local HTTP server, and prints a terminal QR code so mobile clients can import without copying secrets by hand.
- `harness.rs` runs during `nix flake check` to verify that restricted localForwards (like t3code and openwrt) are reachable only by allowed client users and point at the configured target, by tunnel IP and by hostname.

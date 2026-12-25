# nix/modules/services/networking

```nix
./openssh.nix         # Hardened socket-activated sshd and Fail2ban
./pihole              # Local ad-blocking DNS + Unbound DNS-over-TLS cache
./reality-proxy       # Sing-box VLESS+Reality proxy and LAN QR sharer
./traffic-shaping.nix # tc TBF + FQ upload shaper and optional CAKE download shaper
./wireshark.nix       # Wireshark and dumpcap group access
./zapret              # nfqws2 DPI bypass with per-network hostlists
```

Each service works on its own and exposes its own `.enable` switch.

## Single-file services here

- `openssh.nix` enables a hardened sshd with socket activation (zero RAM until someone connects), key-only login (no root, no passwords, no PAM), post-quantum key exchange, Terrapin-safe AES-GCM/CTR ciphers, per-source startup throttling against DHEat DoS, a banner showing the active Git revision, and Ghostty terminfo. By default it also enables Fail2ban (aggressive sshd jail, exponential bantime backoff, RFC 1918 and Tailscale ignore ranges) and accepts `fail2ban.webJails` for QUIC-aware TCP+UDP systemd journal jails.
- `traffic-shaping.nix` runs a hardened oneshot Rust helper (`rust/networking/traffic-shaping.rs`) when the configured interface comes up. It attaches a TBF rate limiter (sustained rate, burst, and peak) with an FQ child qdisc so uploads stay just under an ISP's hard policer ceiling instead of hitting packet-drop cliffs. With `downloadKbit` set, it also redirects received packets through an `ifb-download` device where CAKE holds them just under the line rate, which keeps latency low while this machine downloads. Other devices on the network are not covered.
- `wireshark.nix` enables Wireshark with the dumpcap capability wrapper and adds every listed user to the wireshark group after asserting those users exist.

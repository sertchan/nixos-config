# nix/modules/services/networking

```text
./pihole              # Pi-hole FTL, Unbound DoT upstream, blocklist sync and gravity
./reality-proxy       # sing-box VLESS+Reality server, fallback nginx site and share tool
./traffic-shaping.nix # TBF + fq uplink shaper matching an ISP upload policer
./wireshark.nix       # Wireshark and dumpcap access for mainUser
./zapret              # nfqws2 DPI bypass, per-network hostlists and aged-entry cleanup
```

Each folder exposes a single entry `default.nix` and stays independent unless a host profile connects them

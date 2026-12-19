# nix/modules/services/networking

```nix
./pihole              # pihole ftl, unbound dot upstream and blocklist sync
./reality-proxy       # sing-box vless+reality server, fallback site and share command
./traffic-shaping.nix # tbf + fq upload shaper for isp policers
./wireshark.nix       # wireshark and dumpcap for the main user
./zapret              # nfqws2 dpi bypass, per-network hostlists and cleanup timer
```

each folder works on its own, hosts pick what they want

# nix/modules/services/networking/zapret

```nix
./default.nix           # wires all zapret pieces together
./service.nix           # zapret user, nfqws2@default setup, firewall ports and tmpfiles
./profiles.nix          # http/https ipv4 and ipv6 autodetect profiles
./shared.nix            # shared paths, marks, ttl options and systemd hardening presets
./per-network-state.nix # networkmanager dispatcher and per-network hostlist folder unit
./cleanup.nix           # timer that prunes old domains and idle networks
./tcp-split.nix         # secondary nfqws2@split queue for tcp multisplit
./stella.nix            # dedicated nfqws2@stella queue and stella-dpi group routing
./checks.nix            # build-time nftables and lua strategy self-test
./lua                   # custom nfqws2 lua strategy and its test script
```

rust helpers for network switching and cleanup live under `rust/networking/zapret`

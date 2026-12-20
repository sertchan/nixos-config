# nix/modules/services/networking/pihole

```nix
./default.nix  # wires the pihole module pieces together
./service.nix  # options, pihole-ftl and pihole-web setup plus systemd hardening
./unbound.nix  # local unbound recursive cache forwarding over dot on port 853
./resolver.nix # points systemd-resolved at pihole
./gravity.nix  # blocklist sync service, daily refresh timer and local list watcher
```

rust helpers called by these units live under `rust/networking/pihole`

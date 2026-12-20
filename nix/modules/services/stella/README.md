# nix/modules/services/stella

```nix
./default.nix # imports host and metrics
./host.nix    # zram/vm tuning, socket sysctls and higher nofile limits for scans
./metrics.nix # hardened systemd exporters for rapl, perf, turbostat and nvme smart
```

the rust metric exporters live under `rust/stella`

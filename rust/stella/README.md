# rust/stella

```nix
./nvme.rs      # Parses smartctl JSON into nvme.prom and smart.json every 60s
./perf.rs      # Streams perf stat GPU busy, DRAM bandwidth and CPU counters to perf.prom
./rapl.rs      # Polls /sys/class/powercap energy counters every second to rapl.prom and raw
./turbostat.rs # Streams turbostat C-states, clocks and GPU RC6 to cpu.prom and raw
```

Run as isolated systemd services from `nix/modules/services/stella/metrics.nix`.

Every exporter writes atomically through a temporary file with `O_NOFOLLOW` symlink refusal so stella never reads half-baked files. `rapl.rs` runs unprivileged as hostmetrics-rapl via the powercap group.

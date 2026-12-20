# rust/stella

```nix
./atomic.rs    # Shared file replacement for the four exporters
./nvme.rs      # Parses smartctl JSON into nvme.prom and smart.json every 60s
./perf.rs      # Streams perf stat GPU busy, DRAM bandwidth and CPU counters to perf.prom
./rapl.rs      # Polls /sys/class/powercap energy counters every second to rapl.prom and raw
./turbostat.rs # Streams turbostat C-states, clocks and GPU RC6 to cpu.prom and raw
```

Run as isolated systemd services from `nix/modules/services/stella/metrics.nix`.

Each exporter uses `atomic.rs` to create a temporary file exclusively and rename it over the previous sample. A symbolic link at the temporary path stops the write. Readers see complete samples. The RAPL exporter runs as hostmetrics-rapl with access through the powercap group.

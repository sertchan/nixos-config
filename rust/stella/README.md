# rust/stella

```nix
./nvme.rs      # reads smartctl json and writes nvme prometheus metrics plus smart.json
./perf.rs      # streams perf stat gpu busy, dram bandwidth and cpu counters to perf.prom
./rapl.rs      # polls sysfs powercap energy counters every second to rapl.prom and raw snapshot
./turbostat.rs # streams turbostat c-states, clocks and gpu rc6 to cpu.prom and raw snapshot
```

run as hardened systemd units from `nix/modules/services/stella/metrics.nix`

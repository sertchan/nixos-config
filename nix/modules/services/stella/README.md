# nix/modules/services/stella

```nix
./default.nix # Imports host tuning and metrics exporters
./host.nix    # zram, VM tuning, scan socket buffers and higher nofile limits
./metrics.nix # Hardened systemd exporters for RAPL, perf, turbostat and NVMe
```

Everything this host needs to run Stella scans smoothly and export live hardware counters without giving Stella root privileges.

## What each file does

- `host.nix` configures 100 percent zram swap (since this disk has no swap partition), tunes VM sysctls for fast compressed swap (swappiness 180, page-cluster 0, vfs cache pressure 50, bounded dirty writeback), widens ephemeral ports (10240-65535, reserving 40000-44095), enables task delay accounting, increases socket buffers and netdev backlog, and raises open-file limits (65536 soft / 524288 hard) for the scan user and systemd manager.
- `metrics.nix` runs four hardened Rust exporters from `rust/stella`, writing Prometheus metrics to `/run/stella-metrics/` and raw snapshots to `/run/hostmetrics/`:
  - `hostmetrics` (RAPL energy) runs unprivileged as hostmetrics-rapl in the powercap group. A udev rule and tmpfiles entry grant that group read-only (0440) access to `/sys/class/powercap/intel-rapl*/energy_uj`.
  - `stella-metrics-perf` reads GPU busy and DRAM bandwidth counters with only CAP_PERFMON.
  - `hostmetrics-cpu` runs turbostat with only CAP_PERFMON, CAP_SYS_RAWIO, and read-only access to CPU MSR and DMA latency devices.
  - `hostmetrics-nvme` runs every 60 seconds as a oneshot reading NVMe SMART health via smartctl with CAP_SYS_ADMIN and closed device policy.

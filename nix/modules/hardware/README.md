# nix/modules/hardware

```nix
./intel-gpu.nix  # Intel VAAPI, VPL video runtime and OpenCL compute
./intel-wifi.nix # Keeps Intel iwlwifi out of aggressive sleep states
```

Chip-specific hardware files imported only by hosts that carry that silicon in `nix/systems/default.nix`.

## What each file does and why

- `intel-gpu.nix` enables hardware graphics with the Gen8+ Intel media driver (iHD VAAPI), VPL GPU runtime (Quick Sync decode/encode), and Intel compute runtime (OpenCL), and sets `LIBVA_DRIVER_NAME = "iHD"`.
- `intel-wifi.nix` disables iwlwifi power save and forces active power scheme (`power_save=0`, `power_scheme=1`) to prevent latency spikes and link drops on Intel AX201 cards.

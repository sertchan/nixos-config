# nix/systems/arda-nirvana

```nix
./default.nix # hostname, timezone, enabled profiles and services for this laptop
./system.nix  # hardware scan, disks, luks root, display outputs and cpu thermal path
./tlp.nix     # battery charge thresholds and ac/bat power limits
```

everything specific to my laptop lives here so modules stay machine-independent

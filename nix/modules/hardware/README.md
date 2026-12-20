# nix/modules/hardware

```nix
./intel-gpu.nix  # intel media driver, vpl runtime, compute runtime and vaapi env
./intel-wifi.nix # disables iwlwifi power save and forces active power scheme
```

chip-specific files imported only by machines that have that hardware in `nix/systems/default.nix`

# nix/modules/options

```nix
./device.nix # per-host hardware facts (sound, bluetooth, nic names, thermal sensor, monitors)
./style.nix  # shared palette colors and generated gtk3 @define-color lines
./system.nix # main user, user list, audio and bluetooth enable switches
```

shared options read by both nixos modules and home-manager

# nix/homes/seyhan/desktop/niri

```nix
./default.nix                        # builds wofi-toggle, generates outputs.kdl and links ~/.config/niri
./config/config.kdl                  # entry file that includes the split kdl configs
./config/compositor-geometry.kdl     # gaps, borders, animations and layout widths
./config/hardware-devices.kdl        # keyboard layout, touchpad and mouse settings
./config/keybinds.kdl                # window, workspace, media and launcher shortcuts
./config/startup.kdl                 # processes spawned when niri starts
./config/surface-rules.kdl           # per-app window rules (floating, opacity, sizing)
```

`outputs.kdl` is generated from `modules.device.outputs` per host and merged into `config/` at build time

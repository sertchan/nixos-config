# nix/homes/seyhan/desktop/niri

```nix
./default.nix                    # Builds wofi-toggle, generates outputs.kdl and links config/
./config/config.kdl              # Entry file including all split KDL files
./config/compositor-geometry.kdl # Gaps, borders, animations and column widths
./config/hardware-devices.kdl    # Keyboard layout, touchpad and mouse settings
./config/keybinds.kdl            # Window, workspace, media, screenshot and launcher keys
./config/startup.kdl             # Apps spawned when Niri starts (Waybar, Mako, wallpapers)
./config/surface-rules.kdl       # Per-app window rules (floating, opacity, sizing)
```

`default.nix` turns `osConfig.modules.device.outputs` into `outputs.kdl` and merges it with the KDL config files at build time so monitor layouts stay per-host while keybinds and rules stay shared.

`nix flake check` runs `niri validate` against the generated config so syntax errors fail before activation.

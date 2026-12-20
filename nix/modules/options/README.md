# nix/modules/options

```nix
./device.nix # Per-host hardware facts (NICs, audio, Bluetooth, monitors, thermal)
./fleet.nix  # Shared machine inventory loaded from nix/systems/fleet.toml
./style.nix  # Shared color palette and generated GTK3 color tokens
./system.nix # mainUser, users list, audio and Bluetooth enable switches
```

Shared options read across both NixOS modules and Home Manager (`osConfig`). Keeping declarations here avoids circular imports and keeps host facts in one place.

## What each file declares?

- `device.nix` holds hardware facts about a machine: audio and Bluetooth presence, wireless and wired NIC names, the CPU thermal hwmon path (used by Waybar), and the KDL monitor layout fed into Niri.
- `fleet.nix` loads `nix/systems/fleet.toml` into `modules.fleet.<host>` (architecture, role, location, optional static IPs, and Wake-on-LAN NIC). If a host names a Wake-on-LAN interface, this module enables it and opens UDP port 9.
- `style.nix` defines the shared dark color palette (base, foreground, accent, good, warning, critical) plus read-only GTK3 `@define-color` lines consumed by Waybar, Wofi, Mako, Ghostty, and Neovim.
- `system.nix` declares `mainUser`, `users` (defaulting to the main user, with an assertion that the main user is included), and the audio and Bluetooth enable switches.

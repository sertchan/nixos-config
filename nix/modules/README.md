# nix/modules

```nix
./core     # Base defaults every machine gets
./desktop  # Niri session, audio, Bluetooth, clipboard and fonts
./hardware # Chip-specific GPU and Wi-Fi drivers
./iso      # Minimal Perl-free install CD with this flake embedded
./options  # Shared options read by NixOS and Home Manager
./profiles # Role and ISP presets that flip module switches
./services # Opt-in daemons and network services
```

## How the lego pieces fit?

- `core` and `desktop` are imported as whole directories through their `default.nix` files.
- Hardware, options, profiles, and services are picked individually in `nix/systems/default.nix`, so each machine only pulls what it actually runs.
- Custom options always live under `modules.<area>.<name>`.
- Hardware facts (like having Bluetooth or audio hardware) never start a daemon on their own. A machine states what hardware it owns, then turns the stack on explicitly with `.enable = true`.

# nix/modules/desktop

```nix
./default.nix      # imports everything in this folder
./audio.nix        # pipewire + rtkit, gated by modules.system.audio.enable
./bluetooth.nix    # bluez + mpris-proxy, gated by modules.system.bluetooth.enable
./clipboard.nix    # cliphist history and wl-clip-persist user services
./file-manager.nix # gvfs and udiskie automounter
./fonts.nix        # system font packages and fontconfig defaults
./niri.nix         # niri compositor and wayland portals
```

system-side pieces for a graphical session. user configs live under `nix/homes/seyhan/desktop`

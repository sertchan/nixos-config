# nix/homes/seyhan/desktop

```nix
./default.nix # Imports all session components
./ghostty     # Terminal emulator config and palette
./mako        # Wayland notification popups
./niri        # Scrollable-tiling Wayland compositor KDL configs
./wallpapers  # Wallpaper images and Rust awww rotation daemon
./waybar      # Top status bar modules and GTK3 CSS
./wofi        # App launcher layout and GTK3 CSS
```

Everything tied to the graphical Wayland session lives here. Shared colors come from `nix/modules/options/style.nix` so changing the palette updates the bar, launcher, notifications, terminal, and editor together.

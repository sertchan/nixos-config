# rust/desktop

```nix
./wallpapers.rs  # Starts awww-daemon and rotates wallpapers on a timer
./wofi-toggle.rs # Closes Wofi if open, otherwise launches wofi --show drun
```

Compiled by `nix/homes/seyhan/desktop/wallpapers` and `nix/homes/seyhan/desktop/niri` with store binary paths baked in at build time via `option_env!`.

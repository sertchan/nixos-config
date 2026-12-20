# nix/homes/seyhan/themes

```nix
./default.nix # Imports cursor, GTK and Qt modules
./global.nix  # Adwaita cursor (size 24, GTK + X11, dotIcons off)
./gtk.nix     # adw-gtk3-dark, Adwaita icons, font hinting and dconf dark scheme
./qt.nix      # Breeze Dark theme, generated kdeglobals and Wayland Qt env vars
```

Keeps GTK3, GTK4, and Qt apps aligned on the dark Adwaita/Breeze palette.

- `global.nix` disables dotIcons so Home Manager does not create a `~/.icons` folder.
- `gtk.nix` sets the GNOME window button layout (`appmenu:`) in dconf because GTK4 on Wayland reads titlebar buttons from the settings portal rather than `settings.ini`.
- `qt.nix` merges Breeze Dark colors with font overrides into `~/.config/kdeglobals` and sets the Wayland Qt environment variables (Wayland platform with XCB fallback, no Qt Wayland titlebars, auto scale factor).

# nix/homes/seyhan/desktop/waybar

```nix
./default.nix  # Enables Waybar and imports settings and style
./settings.nix # Bar layout, widgets, Wi-Fi interface and CPU thermal path
./style.nix    # Prepends GTK @define-color tokens from modules.style to style.css
./style.css    # Waybar GTK3 stylesheet
```

`settings.nix` reads host facts from `osConfig` so optional widgets (network, Bluetooth, audio, and CPU temperature via `modules.device.cpuThermal.hwmonPath`) appear only when the machine has those features enabled.

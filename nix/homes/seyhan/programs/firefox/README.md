# nix/homes/seyhan/programs/firefox

```nix
./default.nix    # imports the split firefox pieces
./browser.nix    # package override, default zoom, http/3 and core browser prefs
./extensions.nix # declarative firefox addons
./interface.nix  # toolbar, tab bar and ui layout tweaks
./privacy.nix    # telemetry, tracking protection and dns/doh prefs
```

managed through home-manager's `programs.firefox`

# nix/homes/seyhan/desktop/wofi

```nix
./default.nix # Wofi launcher settings and palette-prefixed GTK3 CSS
./style.css   # Wofi GTK3 stylesheet
```

Configures Wofi as a two-column case-insensitive application launcher (Ghostty as terminal, icons enabled, Escape to close), styled with `modules.style.gtkColorDefinitions` prepended to `style.css` and toggled via `rust/desktop/wofi-toggle.rs`.

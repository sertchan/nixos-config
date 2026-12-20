# nix/homes/seyhan/desktop/waybar

```nix
./default.nix  # enables waybar and imports settings and style
./settings.nix # bar layout, modules, network interface and cpu thermal widget
./style.nix    # prepends shared gtk @define-color palette to style.css
./style.css    # waybar gtk3 stylesheet
```

colors come from the shared palette in `nix/modules/options/style.nix`

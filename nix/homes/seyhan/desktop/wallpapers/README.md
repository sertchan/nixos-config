# nix/homes/seyhan/desktop/wallpapers

```nix
./default.nix # Collects image files and builds Rust wallpaper-daemon
```

Scans this folder for jpg, jpeg, png, and webp images (failing evaluation if none exist), embeds their Nix store paths into wallpaper-daemon (`rust/desktop/wallpapers.rs`), and launches it through awww when Niri starts. Drop new wallpaper images in this folder and rebuild to include them.

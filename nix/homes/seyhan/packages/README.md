# nix/homes/seyhan/packages

```nix
./default.nix # Imports the three package lists
./cli.nix     # Terminal tools (android-tools, codex, claude-code, dust, just, p7zip, zip)
./desktop.nix # GUI apps (KeePassXC, Nautilus, Loupe, PrismLauncher, qBittorrent, Spotify, Tor)
./media.nix   # FFmpeg, ImageMagick, LosslessCut, ffsubsync and pulsemixer
```

Standalone packages with no module configuration live here. Anything that has a Home Manager `programs.<name>` module goes under `nix/homes/seyhan/programs` instead.

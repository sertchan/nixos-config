# nix/homes/seyhan/packages

```nix
./default.nix # imports the three package lists
./cli.nix     # terminal tools (dust, just, p7zip, codex, claude-code, antigravity-cli, etc)
./desktop.nix # gui apps (keepassxc, nautilus, loupe, qbittorrent, spotify, tor-browser, etc)
./media.nix   # ffmpeg, imagemagick, losslesscut, ffsubsync and pulsemixer
```

standalone packages without their own module live here. tools with home-manager modules go under `nix/homes/seyhan/programs`

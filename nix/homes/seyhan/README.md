# nix/homes/seyhan

```nix
./default.nix # Imports home, packages, desktop, programs and themes
./home.nix    # XDG base directories and home-cleanup session variables
./desktop     # Graphical session: Niri, Waybar, Mako, Wofi, Ghostty, wallpapers
./packages    # Standalone CLI, desktop and media packages
./programs    # Configured apps (Neovim, Firefox, Git, SSH, GPG, Cargo, OBS, T3 Code, CLI)
./themes      # Cursor, GTK and Qt dark styling
```

Home modules never declare their own enable switches. When something depends on the machine, they read `osConfig` (device facts, system switches, and palette colors).

## `home.nix`

Enables XDG base directories and `home.preferXdgDirectories` (moving Zsh config under `~/.config/zsh` while keeping `~/.gnupg` untouched) and moves common history and cache files for less, Python, SQLite, Node, npm, and Java out of the home directory.

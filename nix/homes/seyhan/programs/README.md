# nix/homes/seyhan/programs

```nix
./default.nix # imports all program modules
./shared.nix  # one-line enabled tools (bat, btop, direnv, eza, fd, jaq, mpv, ripgrep, vesktop, zoxide, zsh, etc)
./cargo       # cargo-sweep and mold linker config for rust builds
./firefox     # firefox prefs, extensions, ui tweaks and privacy settings
./git         # git identity and default gpg commit signing
./gpg         # gpg-agent and pinentry-qt setup
./neovim      # neovim init, plugins, lsp configs, treesitter and formatter/linter tools
./obs         # obs studio and plugins
./starship    # shell prompt config
./t3code      # t3 code desktop wrapper with antigravity usage probe patch
```

each app with real configuration gets its own folder. simple enable switches sit in `shared.nix`

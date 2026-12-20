# nix/homes/seyhan/programs/neovim

```nix
./default.nix    # Imports all five Neovim Nix modules
./editor.nix     # defaultEditor = true, initLua loader and lsp/ symlink
./palette.nix    # Builds lua/palette.lua from modules.style.colors and merges lua/
./plugins.nix    # Vim plugins installed from nixpkgs
./tools.nix      # Language servers, formatters and linters on Neovim's PATH
./treesitter.nix # Treesitter grammar plugins and queries (22 languages)
./lsp            # Native Neovim LSP definitions (13 servers including nil and nixd)
./lua/config     # Core editor setup (options, keymaps, cmdline, diagnostics, LSP, highlights)
./lua/plugins    # Plugin setup (blink-cmp, conform, fzf-lua, gitsigns, kanagawa, lualine, etc.)
```

Links the lsp and lua folders into `~/.config/nvim` at build time and generates `palette.lua` from `modules.style.colors` so the editor matches the desktop theme.

`lsp/nixd.lua` evaluates the local nixos-config flake registry entry (arda-nirvana) so Nix files get live NixOS and Home Manager option completion right inside Neovim.

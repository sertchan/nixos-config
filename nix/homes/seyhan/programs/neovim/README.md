# nix/homes/seyhan/programs/neovim

```nix
./default.nix    # imports all neovim nix modules
./editor.nix     # neovim init lua entry and ~/.config/nvim/lsp symlink
./palette.nix    # generates lua/palette.lua from modules.style.colors and merges lua/
./plugins.nix    # plugin list installed through nix
./tools.nix      # language servers, formatters and linters on neovim's path
./treesitter.nix # treesitter grammar plugins and queries
./lsp            # per-language native nvim lsp config files (12 servers)
./lua/config     # core editor setup (options, keymaps, cmdline, diagnostics, lsp, treesitter, highlights)
./lua/plugins    # plugin setup modules (blink-cmp, conform, fzf-lua, gitsigns, kanagawa, lualine, nvim-tree, etc)
```

`lsp/` and `lua/` are linked directly into `~/.config/nvim` at build time

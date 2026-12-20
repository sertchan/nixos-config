# nix/homes/seyhan/programs

```nix
./default.nix # Imports shared.nix and every program folder
./shared.nix  # Tuned CLI tools (direnv, eza, fd, mpv, nix-your-shell, ripgrep, Zsh, etc.)
./cargo       # mold linker and cargo-sweep for fast Rust builds
./firefox     # Policies, HTTP/3, uBlock Origin, SponsorBlock and privacy locks
./git         # gitMinimal, GPG signing, histogram/zdiff3, rerere and Rust delta
./gpg         # gpg-agent cache timeouts and pinentry-qt
./neovim      # Neovim init, plugins, 13 native LSPs, Treesitter and linters
./obs         # OBS Studio with Wayland, VAAPI, PipeWire and vkcapture plugins
./ssh         # Hardened SSH client defaults (no agent forwarding, hashed hosts)
./starship    # Shell prompt layout and git/time/duration segments
./t3code      # T3 Code desktop wrapped with Antigravity quota usage patch
```

Apps with dedicated configuration get their own folder. Smaller CLI modules stay in `shared.nix`.

## What `shared.nix` configures

- Direnv uses nix-direnv pinned to the system Nix package (avoiding a duplicate Nix closure) and overrides `direnv_layout_dir` so `.direnv` caches live under `$XDG_CACHE_HOME/direnv/layouts/<sha1>` instead of inside Git repos.
- nix-your-shell keeps `nix develop` and `nix shell` inside Zsh rather than dropping to Bash.
- ripgrep caps long lines at 150 columns with preview, skips `.git/`, and enables smart-case search.
- fd searches hidden files by default while ignoring `.git/` and `.bak` files.
- eza turns on auto icons and lists directories first.
- mpv uses gpu-next with Vulkan and auto-copy hardware decoding, saves watch history, and loads the MPRIS script for media keys.
- Also enables bat, btop, fastfetch, gh, jaq, vesktop, yt-dlp, zoxide, and Zsh.

{
  lib,
  osConfig,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe';
in {
  home.packages = [pkgs.jaq];

  programs = {
    bat.enable = true;
    btop.enable = true;
    direnv = {
      enable = true;
      enableGitIntegration = true;
      silent = true;
      nix-direnv.package = pkgs.nix-direnv.override {nix = osConfig.nix.package;};
      stdlib = ''
        : "''${XDG_CACHE_HOME:=$HOME/.cache}"
        declare -A direnv_layout_dirs
        direnv_layout_dir() {
          local hash
          hash="$(printf '%s' "$PWD" | ${getExe' pkgs.coreutils "sha1sum"} | ${getExe' pkgs.coreutils "cut"} -d ' ' -f 1)"
          echo "''${direnv_layout_dirs[$PWD]:=$XDG_CACHE_HOME/direnv/layouts/$hash}"
        }
      '';
    };
    eza = {
      enable = true;
      icons = "auto";
      extraOptions = [
        "--group-directories-first"
      ];
    };
    fastfetch.enable = true;
    fd = {
      enable = true;
      hidden = true;
      ignores = [
        ".git/"
        "*.bak"
      ];
    };
    gh.enable = true;
    mpv = {
      enable = true;
      scripts = [pkgs.mpvScripts.mpris];
      config = {
        gpu-api = "vulkan";
        hwdec = "auto-copy";
        profile = "gpu-hq";
        save-watch-history = "yes";
        vo = "gpu-next";
      };
    };
    nix-your-shell.enable = true;
    ripgrep = {
      enable = true;
      arguments = [
        "--glob=!.git/*"
        "--max-columns=150"
        "--max-columns-preview"
        "--smart-case"
      ];
    };
    vesktop.enable = true;
    yt-dlp.enable = true;
    zoxide.enable = true;
    zsh.enable = true;
  };
}

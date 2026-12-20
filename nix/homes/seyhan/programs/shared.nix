{pkgs, ...}: {
  home.packages = [pkgs.jaq];

  programs = {
    bat.enable = true;
    btop.enable = true;
    direnv = {
      enable = true;
      enableGitIntegration = true;
      silent = true;
    };
    eza.enable = true;
    fastfetch.enable = true;
    fd.enable = true;
    gh.enable = true;
    mpv.enable = true;
    ripgrep.enable = true;
    vesktop.enable = true;
    yt-dlp.enable = true;
    zoxide.enable = true;
    zsh.enable = true;
  };
}

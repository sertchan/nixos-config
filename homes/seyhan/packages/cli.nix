{pkgs, ...}: {
  home.packages = with pkgs; [
    android-tools
    bc
    antigravity-cli
    claude-code
    codex
    dust
    geekbench
    inotify-tools
    just
    openssl
    p7zip
    psmisc
    tree
    unzip
    zip
  ];
}

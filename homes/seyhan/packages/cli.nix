{pkgs, ...}: {
  home.packages = with pkgs; [
    android-tools
    antigravity-cli
    bc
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

{pkgs, ...}: let
  idleExpiryInSeconds = 24 * 60 * 60;
  hardExpiryInSeconds = 72 * 60 * 60;
in {
  programs.gpg.enable = true;

  services.gpg-agent = {
    enable = true;
    pinentry.package = pkgs.pinentry-qt;
    defaultCacheTtl = idleExpiryInSeconds;
    maxCacheTtl = hardExpiryInSeconds;
  };
}

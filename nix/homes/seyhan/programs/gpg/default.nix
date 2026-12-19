{pkgs, ...}: let
  unattendedWorkInSeconds = 8 * 7 * 24 * 60 * 60;
  idleExpiryInSeconds = unattendedWorkInSeconds;
  hardExpiryInSeconds = unattendedWorkInSeconds;
in {
  programs.gpg.enable = true;

  services.gpg-agent = {
    enable = true;
    pinentry.package = pkgs.pinentry-qt;
    defaultCacheTtl = idleExpiryInSeconds;
    maxCacheTtl = hardExpiryInSeconds;
  };
}

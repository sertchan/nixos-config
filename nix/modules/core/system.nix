{
  inputs ? {},
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault mkIf;
in {
  documentation = {
    nixos.enable = false;
    doc.enable = false;
    info.enable = false;
  };

  programs = {
    command-not-found.enable = mkDefault false;
    nix-ld.enable = mkDefault true;
  };

  services = {
    journald.settings.Journal.SystemMaxUse = "500M";
    speechd.enable = false;
    userborn.enable = mkDefault true;
  };

  system.configurationRevision = mkIf (inputs ? self) (mkDefault (inputs.self.shortRev or inputs.self.dirtyShortRev or "dirty"));

  systemd.enableStrictShellChecks = true;
}

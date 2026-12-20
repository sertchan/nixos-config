{lib, ...}: let
  inherit (lib.modules) mkDefault;
in {
  documentation = {
    nixos.enable = false;
    doc.enable = false;
    info.enable = false;
  };

  programs.nix-ld.enable = mkDefault true;

  services.journald.settings.Journal.SystemMaxUse = "500M";
}

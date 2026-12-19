{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault;
in {
  boot = {
    kernelPackages = mkDefault pkgs.linuxPackages_latest;
    loader = {
      systemd-boot = {
        enable = mkDefault true;
        editor = mkDefault false;
        configurationLimit = mkDefault 10;
      };
      efi.canTouchEfiVariables = mkDefault true;
    };
  };
}

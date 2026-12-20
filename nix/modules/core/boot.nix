{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault;
in {
  boot = {
    kernelPackages = mkDefault pkgs.linuxPackages_latest;
    initrd.compressorArgs = mkDefault ["-19" "-T0"];
    loader = {
      timeout = mkDefault 2;
      systemd-boot = {
        enable = mkDefault true;
        editor = mkDefault false;
        configurationLimit = mkDefault 10;
        consoleMode = mkDefault "max";
        bootCounting.enable = mkDefault true;
      };
      efi.canTouchEfiVariables = mkDefault true;
    };
  };
}

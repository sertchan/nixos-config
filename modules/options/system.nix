{lib, ...}: let
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) str;
in {
  options.modules.system = {
    mainUser = mkOption {
      type = str;
      example = "seyhan";
      description = "Primary login account created by core modules and used by desktop, home and service defaults";
    };

    audio.enable = mkEnableOption "the pipewire audio stack";
    bluetooth.enable = mkEnableOption "the bluetooth stack";
  };
}

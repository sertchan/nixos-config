{lib, ...}: let
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) str;
in {
  options.modules.system = {
    mainUser = mkOption {
      type = str;
      example = "seyhan";
      description = "Main login username used by core, desktop, home and service modules";
    };

    audio.enable = mkEnableOption "pipewire audio";
    bluetooth.enable = mkEnableOption "bluetooth";
  };
}

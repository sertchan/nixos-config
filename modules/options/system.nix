{lib, ...}: let
  inherit (lib.options) mkEnableOption;
in {
  options.modules.system = {
    audio.enable = mkEnableOption "the pipewire audio stack";
    bluetooth.enable = mkEnableOption "the bluetooth stack";
  };
}

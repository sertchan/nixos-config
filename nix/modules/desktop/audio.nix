{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkIf;

  cfg = config.modules.system.audio;
  dev = config.modules.device;
in {
  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = dev.hasSound;
        message = "${config.networking.hostName}: modules.system.audio.enable needs modules.device.hasSound = true";
      }
    ];

    security.rtkit.enable = true;

    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };
  };
}

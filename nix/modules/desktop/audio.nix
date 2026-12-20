{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkForce mkIf;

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

    services = {
      pulseaudio.enable = mkForce false;

      pipewire = {
        enable = true;
        alsa = {
          enable = true;
          support32Bit = true;
        };
        pulse.enable = true;
        extraConfig.pipewire."10-defaults"."context.properties" = {
          "core.daemon" = true;
          "settings.check-quantum" = true;
        };
        wireplumber.extraConfig."10-bluez"."monitor.bluez.properties" = {
          "bluez5.enable-sbc-xq" = true;
          "bluez5.enable-msbc" = true;
          "bluez5.enable-hw-volume" = true;
          "bluez5.a2dp.ldac.quality" = "hq";
          "bluez5.roles" = [
            "a2dp_sink"
            "a2dp_source"
            "bap_sink"
            "bap_source"
            "hfp_hf"
            "hfp_ag"
            "hsp_hs"
            "hsp_ag"
          ];
        };
      };
    };
  };
}

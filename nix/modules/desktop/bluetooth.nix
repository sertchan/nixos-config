{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkIf;

  cfg = config.modules.system.bluetooth;
  dev = config.modules.device;
in {
  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = dev.hasBluetooth;
        message = "${config.networking.hostName}: modules.system.bluetooth.enable needs modules.device.hasBluetooth = true";
      }
    ];

    hardware.bluetooth = {
      enable = true;
      disabledPlugins = ["sap"];
      settings = {
        General = {
          Experimental = true;
          FastConnectable = true;
          KernelExperimental = true;
          MultiProfile = "multiple";
        };
        Policy = {
          AutoEnable = true;
          ReconnectAttempts = 7;
          ReconnectIntervals = "1, 2, 4, 8, 16, 32, 64";
        };
      };
    };

    systemd.user.services.mpris-proxy = {
      wantedBy = ["default.target"];
      serviceConfig = {
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}

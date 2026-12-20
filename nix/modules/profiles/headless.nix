{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault mkForce mkIf mkOverride;
  inherit (lib.options) mkEnableOption;

  cfg = config.modules.profiles.headless;
in {
  options.modules.profiles.headless.enable = mkEnableOption "headless server defaults (watchdog, no emergency mode, no fonts or sleep)";

  config = mkIf cfg.enable {
    boot.kernelParams = [
      "panic=1"
      "boot.panic_on_fail"
    ];

    environment.variables.BROWSER = mkDefault "echo";

    fonts = {
      packages = mkForce [];
      fontDir.enable = mkForce false;
      fontconfig.enable = mkForce false;
    };

    networking.firewall.allowPing = mkOverride 900 true;

    nix.registry = mkForce {};

    services.udisks2.enable = mkForce false;

    xdg = {
      sounds.enable = mkForce false;
      mime.enable = mkForce false;
      menus.enable = mkForce false;
      icons.enable = mkForce false;
      autostart.enable = mkForce false;
    };

    systemd = {
      enableEmergencyMode = false;

      settings.Manager = {
        RuntimeWatchdogSec = "20s";
        RebootWatchdogSec = "30s";
      };

      sleep.settings.Sleep = {
        AllowSuspend = false;
        AllowHibernation = false;
      };
    };
  };
}

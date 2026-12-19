{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault mkIf;
  inherit (lib.options) mkEnableOption;

  cfg = config.modules.profiles.turkTelekom;
in {
  options.modules.profiles.turkTelekom.enable = mkEnableOption ''
    ISP defaults for Turk Telekom lines

    Enables DPI bypass through zapret and IPv4-first routing to avoid international
    IPv6 detours. Line-rate upload shaping stays per-host under
    modules.services.trafficShaping because plan speeds vary by subscription
  '';

  config = mkIf cfg.enable {
    modules.services = {
      ipv4Only.enable = mkDefault true;
      zapret.enable = mkDefault true;
    };
  };
}

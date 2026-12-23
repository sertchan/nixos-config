{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault mkIf mkRemovedOptionModule mkRenamedOptionModule;
  inherit (lib.options) mkEnableOption;

  cfg = config.modules.profiles.isp.turkTelekom;
in {
  imports = [
    (mkRemovedOptionModule ["modules" "services" "ipv4Only"] ''
      Removed, because IPv6 now works like any other address family. Delete the setting
    '')
    (mkRemovedOptionModule ["modules" "profiles" "isp" "turkTelekom" "ipv6RouteTable"] ''
      Removed, because IPv6 routes now stay in the main table. Delete the setting
    '')
    (mkRenamedOptionModule ["modules" "profiles" "turkTelekom"] ["modules" "profiles" "isp" "turkTelekom"])
  ];

  options.modules.profiles.isp.turkTelekom.enable = mkEnableOption "Turk Telekom defaults (zapret DPI bypass)";

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = !(config.modules.services.realityProxy.enable or false) || config.modules.services.zapret.enable;
        message = "realityProxy on Turk Telekom needs modules.services.zapret enabled";
      }
    ];

    modules.services.zapret.enable = mkDefault true;
  };
}

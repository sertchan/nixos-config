{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault mkIf mkRemovedOptionModule mkRenamedOptionModule;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) ints;

  cfg = config.modules.profiles.isp.turkTelekom;
in {
  imports = [
    (mkRemovedOptionModule ["modules" "services" "ipv4Only"] ''
      Merged into modules.profiles.isp.turkTelekom. Enable that instead
    '')
    (mkRenamedOptionModule ["modules" "profiles" "turkTelekom"] ["modules" "profiles" "isp" "turkTelekom"])
  ];

  options.modules.profiles.isp.turkTelekom = {
    enable = mkEnableOption "Turk Telekom defaults (zapret + IPv4-first outbound routing)";

    ipv6RouteTable = mkOption {
      type = ints.positive;
      default = 100;
      description = "Separate routing table for NetworkManager IPv6 routes so they stay out of main";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = !(config.modules.services.realityProxy.enable or false) || config.modules.services.zapret.enable;
        message = "realityProxy on Turk Telekom needs modules.services.zapret enabled";
      }
    ];

    modules.services = {
      zapret.enable = mkDefault true;
      realityProxy.addressStrategy = mkDefault "prefer_ipv4";
    };

    networking = {
      getaddrinfo.precedence = {
        "::ffff:0:0/96" = 100;
        "::1/128" = 50;
        "::/0" = 40;
        "2002::/16" = 30;
        "::/96" = 20;
      };

      networkmanager.connectionConfig."ipv6.route-table" = cfg.ipv6RouteTable;
    };
  };
}

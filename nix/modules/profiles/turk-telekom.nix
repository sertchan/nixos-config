{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault mkIf mkRemovedOptionModule;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) ints;

  cfg = config.modules.profiles.turkTelekom;
in {
  imports = [
    (mkRemovedOptionModule ["modules" "services" "ipv4Only"] ''
      Merged into modules.profiles.turkTelekom, because broken international IPv6
      peering is part of the Turk Telekom profile. Enable modules.profiles.turkTelekom
      instead
    '')
  ];

  options.modules.profiles.turkTelekom = {
    enable = mkEnableOption ''
      ISP defaults for Turk Telekom lines

      Enables DPI bypass through zapret and IPv4-first outbound routing while
      keeping the IPv6 kernel stack and loopback alive for dual-stack listeners.
      Line-rate upload shaping stays per-host under modules.services.trafficShaping
      because plan speeds vary by subscription
    '';

    ipv6RouteTable = mkOption {
      type = ints.positive;
      default = 100;
      description = "Routing table where NetworkManager places IPv6 routes so they stay out of the main table";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = !(config.modules.services.realityProxy.enable or false) || config.modules.services.zapret.enable;
        message = "Proxy clients on a Turk Telekom line would leave without DPI bypass. Keep modules.services.zapret enabled or disable modules.services.realityProxy";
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

{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkIf;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) ints;

  cfg = config.modules.services.ipv4Only;
in {
  options.modules.services.ipv4Only = {
    enable = mkEnableOption ''
      IPv4-first outbound routing for ISPs whose IPv6 peering detours through distant transit

      Keeps the IPv6 kernel stack and loopback alive for dual-stack listeners while moving
      NetworkManager IPv6 routes out of the main routing table and raising IPv4 getaddrinfo
      precedence
    '';

    routeTable = mkOption {
      type = ints.positive;
      default = 100;
      description = "Routing table where NetworkManager places IPv6 routes so they stay out of the main table";
    };
  };

  config = mkIf cfg.enable {
    networking = {
      getaddrinfo.precedence = {
        "::ffff:0:0/96" = 100;
        "::1/128" = 50;
        "::/0" = 40;
        "2002::/16" = 30;
        "::/96" = 20;
      };

      networkmanager.connectionConfig."ipv6.route-table" = cfg.routeTable;
    };
  };
}

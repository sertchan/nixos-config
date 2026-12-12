{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkForce mkIf;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) listOf port str;

  cfg = config.modules.services.pihole;

  loopback = "127.0.0.1";
  queryRetentionDays = 30;
in {
  options.modules.services.pihole = {
    enable = mkEnableOption "Pi-hole filtering in front of a caching Unbound that forwards over DNS over TLS";

    port = mkOption {
      type = port;
      default = 5354;
      description = ''
        Loopback port Pi-hole answers on

        It stays off 53 so systemd-resolved keeps its stub, and resolved forwards
        every query here
      '';
    };

    webPort = mkOption {
      type = port;
      default = 8053;
      description = "Loopback port of the Pi-hole dashboard, reachable only from this machine";
    };

    upstreamPort = mkOption {
      type = port;
      default = 5335;
      description = "Loopback port Unbound answers Pi-hole on";
    };

    upstreams = mkOption {
      type = listOf str;
      default = [
        "1.1.1.1@853#cloudflare-dns.com"
        "1.0.0.1@853#cloudflare-dns.com"
        "2606:4700:4700::1111@853#cloudflare-dns.com"
        "2606:4700:4700::1001@853#cloudflare-dns.com"
      ];
      description = ''
        DNS over TLS servers Unbound forwards to, as address@port#name

        Plain recursion is not an option here, since the ISP answers queries for
        blocked names on port 53 with forged ICMP and reads every other one
      '';
    };

    lists = mkOption {
      type = listOf str;
      default = [
        "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.txt"
        "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/tif.txt"
        "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/doh.txt"
      ];
      description = ''
        Blocklists gravity downloads, in any format Pi-hole reads

        These are the only lists Pi-hole keeps. A list added through the dashboard
        or the API is removed on the next activation or boot
      '';
    };
  };

  config = mkIf cfg.enable {
    services = {
      pihole-ftl = {
        enable = true;
        lists = map (url: {inherit url;}) cfg.lists;
        queryLogDeleter = {
          enable = true;
          age = queryRetentionDays;
          interval = "daily";
        };
        settings = {
          dns = {
            inherit (cfg) port;
            interface = "lo";
            listeningMode = "BIND";
            upstreams = ["${loopback}#${toString cfg.upstreamPort}"];
            domainNeeded = true;
            bogusPriv = true;
          };
          database.maxDBdays = queryRetentionDays;
          ntp = {
            ipv4.active = false;
            ipv6.active = false;
            sync.active = false;
          };
          webserver.api.cli_pw = true;
        };
      };

      pihole-web = {
        enable = true;
        hostName = "localhost";
        ports = ["${loopback}:${toString cfg.webPort}"];
      };
    };

    systemd.services.pihole-ftl.serviceConfig = {
      AmbientCapabilities = mkForce [""];
      CapabilityBoundingSet = mkForce [""];
      DevicePolicy = "closed";
      IPAddressAllow = "localhost";
      IPAddressDeny = "any";
      KeyringMode = "private";
      PrivateIPC = true;
      PrivateUsers = true;
      ProtectClock = true;
      ProtectHome = mkForce true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectProc = "invisible";
      RemoveIPC = true;
      RestrictAddressFamilies = mkForce "AF_UNIX AF_INET AF_INET6 AF_NETLINK";
      SystemCallArchitectures = "native";
      SystemCallErrorNumber = "EPERM";
      SystemCallFilter = ["@system-service" "~@privileged @resources"];
      UMask = "0077";
    };
  };
}

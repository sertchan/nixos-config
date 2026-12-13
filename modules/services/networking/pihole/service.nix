{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkForce mkIf mkRemovedOptionModule;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) listOf nullOr port str;

  cfg = config.modules.services.pihole;

  loopback = "127.0.0.1";
  queryRetentionDays = 30;
  cachedAnswers = 50000;
  staleAnswerSeconds = 86400;
  chromePrefetchCheck = "dns-tunnel-check.googlezip.net";
in {
  options.modules.services.pihole = {
    enable = mkEnableOption "Pi-hole filtering in front of an Unbound that recurses over UDP, with a TCP Unbound through zapret for blocked names";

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
      description = "Loopback port of the Pi-hole dashboard, reachable from this machine and through modules.services.realityProxy.dashboard";
    };

    environmentFile = mkOption {
      type = str;
      default = "/var/lib/secrets/pihole-web.env";
      description = ''
        Root-only file outside the store holding FTLCONF_webserver_api_password=<password>

        FTL hashes the password itself, so the dashboard and API ask for it while the
        plaintext never enters a Nix expression. Without the file the dashboard stays open
      '';
    };

    upstreamPort = mkOption {
      type = port;
      default = 5335;
      description = "Loopback port Unbound answers Pi-hole on";
    };

    blockedNamePort = mkOption {
      type = port;
      default = 5336;
      description = ''
        Loopback port of the second Unbound, which recurses only over TCP through zapret

        Pi-hole asks the UDP Unbound first and turns to this one only when that answer
        fails, since the ISP answers UDP queries for blocked names with forged ICMP
      '';
    };

    lists = mkOption {
      type = listOf str;
      default = [];
      description = ''
        Blocklists gravity downloads, in any format Pi-hole reads

        These and modules.services.pihole.localLists are the only lists Pi-hole keeps.
        A list added through the dashboard or the API is removed on the next activation or boot
      '';
    };

    hiddenDomains = mkOption {
      type = listOf str;
      default = [];
      example = ["\\.arpa$"];
      description = ''
        Regular expressions of domains the dashboard leaves out of the query log and the top lists

        Pi-hole still answers and counts these queries
      '';
    };

    localLists = {
      directory = mkOption {
        type = nullOr str;
        default = null;
        example = "/home/seyhan/sertchan/stella/lists";
        description = ''
          Folder of blocklists on this machine, or null to use none

          Every Pi-hole unit sees the folder read-only, so it may sit in a home that the
          pihole user cannot enter. Gravity runs again whenever one of the files changes
        '';
      };

      files = mkOption {
        type = listOf str;
        default = [];
        example = ["standard/ads/domains.txt"];
        description = "Blocklists inside modules.services.pihole.localLists.directory, as paths relative to it";
      };
    };
  };

  imports = [
    (mkRemovedOptionModule ["modules" "services" "pihole" "upstreams"] ''
      Removed, because Unbound now recurses from the root servers over TCP instead of
      forwarding to a DNS over TLS provider.
    '')
  ];

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = config.modules.services.zapret.enable;
        message = "Unbound falls back to plain TCP 53 for blocked names, which only zapret desyncs. Enable modules.services.zapret or disable modules.services.pihole.";
      }
    ];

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
            upstreams = map (port: "${loopback}#${toString port}") [cfg.upstreamPort cfg.blockedNamePort];
            domainNeeded = true;
            bogusPriv = true;
            blocking.mode = "NULL";
            specialDomains = {
              mozillaCanary = true;
              iCloudPrivateRelay = false;
            };
            cache = {
              size = cachedAnswers;
              optimizer = staleAnswerSeconds;
            };
          };
          database = {
            maxDBdays = queryRetentionDays;
            network.parseARPcache = false;
          };
          ntp = {
            ipv4.active = false;
            ipv6.active = false;
            sync.active = false;
          };
          webserver.api = {
            cli_pw = true;
            excludeDomains = cfg.hiddenDomains;
          };
          misc.dnsmasq_lines = ["strict-order" "address=/${chromePrefetchCheck}/"];
        };
      };

      pihole-web = {
        enable = true;
        hostName = "localhost";
        ports = ["${loopback}:${toString cfg.webPort}"];
      };
    };

    systemd.services.pihole-ftl.serviceConfig = {
      EnvironmentFile = "-${cfg.environmentFile}";
      AmbientCapabilities = mkForce [""];
      CapabilityBoundingSet = mkForce [""];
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

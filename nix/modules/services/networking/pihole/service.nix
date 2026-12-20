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
in {
  options.modules.services.pihole = {
    enable = mkEnableOption "Pi-hole with Unbound DoT upstream";

    port = mkOption {
      type = port;
      default = 5354;
      description = "Loopback DNS port for Pi-hole (systemd-resolved forwards here from port 53)";
    };

    webPort = mkOption {
      type = port;
      default = 8053;
      description = "Loopback port for the Pi-hole web UI";
    };

    environmentFile = mkOption {
      type = str;
      default = "/var/lib/secrets/pihole-web.env";
      description = "Root-only env file with FTLCONF_webserver_api_password=<password> (kept outside the Nix store)";
    };

    upstreamPort = mkOption {
      type = port;
      default = 5335;
      description = "Loopback port where Unbound listens for Pi-hole";
    };

    upstream = {
      host = mkOption {
        type = str;
        default = "cloudflare-dns.com";
        example = "dns.quad9.net";
        description = "TLS hostname verified for the upstream DoT resolver";
      };

      addresses = mkOption {
        type = listOf str;
        default = ["1.1.1.1" "1.0.0.1"];
        example = ["9.9.9.9" "149.112.112.112"];
        description = "Upstream DoT resolver IPs on port 853";
      };
    };

    lists = mkOption {
      type = listOf str;
      default = [];
      description = "Blocklist URLs synced into Pi-hole (anything added manually in the UI gets removed on sync)";
    };

    hiddenDomains = mkOption {
      type = listOf str;
      default = [];
      example = ["\\.arpa$"];
      description = "Domain regexes hidden from the Pi-hole query log and top lists";
    };

    localLists = {
      directory = mkOption {
        type = nullOr str;
        default = null;
        example = "/home/seyhan/sertchan/stella/lists";
        description = "Local directory of blocklist files bind-mounted read-only into Pi-hole, or null to disable";
      };

      files = mkOption {
        type = listOf str;
        default = [];
        example = ["ads/domains.txt"];
        description = "Blocklist paths relative to modules.services.pihole.localLists.directory";
      };
    };
  };

  imports = [
    (mkRemovedOptionModule ["modules" "services" "pihole" "upstreams"] ''
      Removed because Unbound forwards over DoT directly
    '')
    (mkRemovedOptionModule ["modules" "services" "pihole" "blockedNamePort"] ''
      Removed with the second Unbound instance
    '')
  ];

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
            blocking.mode = "NX";
            specialDomains = {
              mozillaCanary = true;
              iCloudPrivateRelay = false;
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
      Nice = -5;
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

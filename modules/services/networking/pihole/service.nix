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
    enable = mkEnableOption "Pi-hole filtering in front of an Unbound that forwards to Cloudflare over DNS over TLS";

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
      description = "Loopback port of the Pi-hole dashboard, reachable from this machine and through modules.services.realityProxy.localForwards";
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

    upstream = {
      host = mkOption {
        type = str;
        default = "cloudflare-dns.com";
        example = "dns.quad9.net";
        description = "TLS server name verified on the upstream DNS over TLS resolver";
      };

      addresses = mkOption {
        type = listOf str;
        default = ["1.1.1.1" "1.0.0.1"];
        example = ["9.9.9.9" "149.112.112.112"];
        description = "Upstream DNS over TLS resolver IP addresses Unbound forwards to on port 853";
      };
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
        example = ["ads/domains.txt"];
        description = "Blocklists inside modules.services.pihole.localLists.directory, as paths relative to it";
      };
    };
  };

  imports = [
    (mkRemovedOptionModule ["modules" "services" "pihole" "upstreams"] ''
      Removed, because Unbound itself forwards to Cloudflare over DNS over TLS.
    '')
    (mkRemovedOptionModule ["modules" "services" "pihole" "blockedNamePort"] ''
      Removed with the second Unbound, because DNS over TLS to Cloudflare reaches
      names the ISP blocks without a TCP 53 fallback.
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

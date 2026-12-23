{
  config,
  lib,
  ...
}: let
  inherit (builtins) attrNames attrValues concatMap length listToAttrs match;
  inherit (lib.attrsets) mapAttrsToList nameValuePair;
  inherit (lib.lists) all any imap0 unique;
  inherit (lib.modules) mkForce mkIf mkRemovedOptionModule mkRenamedOptionModule;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.types) attrsOf bool enum listOf nullOr port str submodule;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  keysUnit = "sing-box-reality-keys.service";
  memoryCeiling = "512M";
  goMemoryLimit = "384MiB";
  goGarbagePercent = "200";
  taskCeiling = 512;
  fingerprints = ["chrome" "edge" "firefox" "ios" "safari"];
  addressStrategies = ["prefer_ipv4" "prefer_ipv6" "ipv4_only" "ipv6_only"];
  clientName = "[A-Za-z0-9]([A-Za-z0-9 ._-]*[A-Za-z0-9])?";
  forwardEndpoints = mapAttrsToList (_: fwd: "${fwd.address}:${toString fwd.tunnelPort}") cfg.localForwards;
  forwardHostnames = concatMap (fwd: fwd.hostnames) (attrValues cfg.localForwards);
in {
  imports = [
    (mkRemovedOptionModule ["modules" "services" "wireguardServer"] ''
      Removed in favor of modules.services.realityProxy
    '')
    (mkRemovedOptionModule ["modules" "services" "realityProxy" "camouflage"] ''
      Moved per client to modules.services.realityProxy.users.<name>.sni
    '')
    (mkRemovedOptionModule ["modules" "services" "realityProxy" "dashboard"] ''
      Replaced by modules.services.realityProxy.localForwards
    '')
    (mkRenamedOptionModule ["modules" "services" "realityProxy" "probeCamouflage"] ["modules" "services" "realityProxy" "defaultSni"])
  ];

  options.modules.services.realityProxy = {
    enable = mkEnableOption "VLESS Reality proxy server";

    port = mkOption {
      type = port;
      default = 443;
      description = "Public TCP port for clients (nftables redirects it to sing-box on a high port)";
    };

    defaultSni = mkOption {
      type = str;
      default =
        if cfg.website.enable
        then cfg.endpoint
        else "www.google.com";
      defaultText = literalExpression ''if config.modules.services.realityProxy.website.enable then config.modules.services.realityProxy.endpoint else "www.google.com"'';
      example = "www.apple.com";
      description = "Default client SNI and fallback target for unknown TLS probes (must match at least one client)";
    };

    endpoint = mkOption {
      type = str;
      example = "edge.example.com";
      description = "Public hostname or IP embedded into client profiles";
    };

    clientResolver = {
      address = mkOption {
        type = str;
        default = "127.0.0.53";
        example = "127.0.0.1";
        description = "Loopback DNS server for tunnel clients (each client binds a distinct 127.0.0.x source IP)";
      };

      port = mkOption {
        type = port;
        default = 53;
        description = "Port for modules.services.realityProxy.clientResolver.address";
      };
    };

    nxdomainSuffixes = mkOption {
      type = listOf str;
      default = [];
      example = ["arpa"];
      description = "Domain suffixes answered with NXDOMAIN directly in sing-box before hitting clientResolver";
    };

    handshakeResolver = {
      address = mkOption {
        type = str;
        default = "127.0.0.53";
        example = "127.0.0.1";
        description = "Loopback DNS server used to resolve Reality handshake targets";
      };

      port = mkOption {
        type = port;
        default = 53;
        description = "Port for modules.services.realityProxy.handshakeResolver.address";
      };
    };

    addressStrategy = mkOption {
      type = enum addressStrategies;
      default = "prefer_ipv6";
      description = "Address family sing-box uses for client traffic. The value ipv4_only also rejects connections to IPv6 addresses";
    };

    localForwards = mkOption {
      type = attrsOf (submodule ({name, ...}: {
        options = {
          hostnames = mkOption {
            type = listOf str;
            default = ["${name}.home"];
            defaultText = literalExpression ''["<name>.home"]'';
            example = ["router.home" "router.example"];
            description = "Names clients can open on port ${toString shared.httpPort} instead of the tunnel IP";
          };

          address = mkOption {
            type = str;
            example = "10.53.0.80";
            description = "Tunnel IP clients connect to for this forward";
          };

          tunnelPort = mkOption {
            type = port;
            example = 80;
            description = "Tunnel TCP port for this forward";
          };

          targetAddress = mkOption {
            type = str;
            default = shared.loopback;
            defaultText = "127.0.0.1";
            example = "192.168.1.1";
            description = "Address receiving forwarded traffic. Any address outside this machine needs restricted";
          };

          targetPort = mkOption {
            type = port;
            example = 8053;
            description = "TCP port on targetAddress receiving forwarded traffic";
          };

          proxyPort = mkOption {
            type = nullOr port;
            default = null;
            example = 8090;
            description = "Loopback port where nginx passes hostname traffic on with targetAddress as the Host header. Set it for devices that redirect names they do not know";
          };

          restricted = mkOption {
            type = bool;
            default = false;
            description = "Limit access to clients listing this forward in allowedForwards";
          };
        };
      }));
      default = {};
      description = "TCP ports of this machine or its LAN exposed inside the encrypted tunnel";
    };

    users = mkOption {
      type = attrsOf (submodule {
        imports = [
          (mkRenamedOptionModule ["camouflage"] ["sni"])
        ];

        options = {
          allowedForwards = mkOption {
            type = listOf str;
            default = [];
            example = ["t3code"];
            description = "Restricted localForwards names this client can access";
          };

          sni = mkOption {
            type = str;
            default = cfg.defaultSni;
            defaultText = literalExpression "config.modules.services.realityProxy.defaultSni";
            example = "www.apple.com";
            description = "TLS 1.3 + X25519 hostname imitated for this client's Reality handshake";
          };

          fingerprint = mkOption {
            type = enum fingerprints;
            default = "safari";
            example = "chrome";
            description = "uTLS browser fingerprint for this client";
          };
        };
      });
      default = {};
      example = literalExpression ''
        {
          "Arda iPhone 13" = {};
          "Arda Galaxy Tab S9 Ultra" = {
            fingerprint = "chrome";
          };
        }
      '';
      description = "Allowed clients keyed by display name (UUIDs live in /var/lib/sing-box/reality, share via sudo reality-link)";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = all (name: match clientName name != null) (attrNames cfg.users);
        message = "realityProxy.users names may only contain letters, digits, spaces, dots, dashes or underscores (no leading or trailing spaces)";
      }
      {
        assertion = cfg.users != {};
        message = "realityProxy.users is empty. Add a client or disable realityProxy";
      }
      {
        assertion = cfg.port != shared.servicePort;
        message = "realityProxy.port cannot be ${toString cfg.port} because sing-box already listens there";
      }
      {
        assertion = any (user: user.sni == cfg.defaultSni) (attrValues cfg.users);
        message = "realityProxy.defaultSni (${cfg.defaultSni}) must match at least one client's sni";
      }
      {
        assertion = all (user: all (fwd: cfg.localForwards ? ${fwd}) user.allowedForwards) (attrValues cfg.users);
        message = "realityProxy.users references an unknown forward in allowedForwards";
      }
      {
        assertion = length forwardEndpoints == length (unique forwardEndpoints);
        message = "Two realityProxy.localForwards entries share the same address and tunnelPort";
      }
      {
        assertion = length forwardHostnames == length (unique forwardHostnames);
        message = "Two realityProxy.localForwards entries share a hostname. Give each forward its own hostnames";
      }
      {
        assertion = all (fwd: fwd.targetAddress == shared.loopback || fwd.restricted) (attrValues cfg.localForwards);
        message = "A realityProxy.localForwards entry leaves this machine but is open to every client. Set restricted = true on it";
      }
    ];

    services.sing-box = {
      enable = true;
      settings = shared.mkSettings {
        secrets = shared.secretDir;
        inherit (cfg) users;
      };
    };

    systemd.services.sing-box = {
      requires = [keysUnit];
      after = [keysUnit];
      environment = {
        GOGC = goGarbagePercent;
        GOMEMLIMIT = goMemoryLimit;
      };
      serviceConfig = {
        AmbientCapabilities = mkForce [""];
        CapabilityBoundingSet = mkForce [""];
        DevicePolicy = "closed";
        ExecPaths = ["/nix/store"];
        InaccessiblePaths = ["-${shared.secretDir}"];
        KeyringMode = "private";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        MemoryMax = memoryCeiling;
        Nice = -10;
        NoExecPaths = ["/"];
        NoNewPrivileges = true;
        OOMScoreAdjust = -500;
        PrivateDevices = true;
        PrivateIPC = true;
        PrivateTmp = true;
        PrivateUsers = true;
        ProcSubset = "pid";
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RemoveIPC = true;
        RestrictAddressFamilies = "AF_INET AF_INET6 AF_NETLINK";
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallErrorNumber = "EPERM";
        SystemCallFilter = ["@system-service" "~@privileged @resources"];
        TasksMax = taskCeiling;
        UMask = "0077";
      };
    };

    networking = {
      hosts = listToAttrs (imap0 (index: name: nameValuePair (shared.deviceAddress index) [(shared.deviceHost name)]) (attrNames cfg.users));

      firewall.extraInputRules = ''
        tcp dport ${toString shared.servicePort} ct original proto-dst ${toString cfg.port} accept
      '';

      nftables = {
        tables.reality-proxy = {
          family = "inet";
          content = ''
            chain prerouting {
              type nat hook prerouting priority dstnat; policy accept;
              iifname != "lo" tcp dport ${toString cfg.port} redirect to :${toString shared.servicePort}
            }
            chain input {
              type filter hook input priority filter - 1; policy accept;
              iifname "lo" tcp dport ${toString shared.servicePort} reject with tcp reset
            }
            chain output {
              type filter hook output priority filter; policy accept;
              meta skuid "${shared.user}" fib daddr type local ip daddr != 127.0.0.0/8 reject
              meta skuid "${shared.user}" fib daddr type local ip6 daddr != ::1 reject
            }
          '';
        };

        preCheckRuleset = ''
          sed 's/skuid "${shared.user}"/skuid root/g' -i ruleset.conf
        '';
      };
    };
  };
}

{
  config,
  lib,
  ...
}: let
  inherit (builtins) attrNames attrValues listToAttrs match;
  inherit (lib.attrsets) nameValuePair;
  inherit (lib.lists) all any imap0;
  inherit (lib.modules) mkForce mkIf mkRemovedOptionModule;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.types) attrsOf enum listOf nullOr port str submodule;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  memoryCeiling = "512M";
  taskCeiling = 512;
  fingerprints = ["chrome" "edge" "firefox" "ios" "safari"];
  clientName = "[A-Za-z0-9]([A-Za-z0-9 ._-]*[A-Za-z0-9])?";
in {
  imports = [
    (mkRemovedOptionModule ["modules" "services" "wireguardServer"] ''
      Removed, because WireGuard has no obfuscation and DPI recognises its
      handshake. Clients connect through modules.services.realityProxy, which
      also leaves through zapret
    '')
    (mkRemovedOptionModule ["modules" "services" "realityProxy" "camouflage"] ''
      Moved to each client, because devices imitate different sites. Set
      modules.services.realityProxy.users.<name>.camouflage instead
    '')
  ];

  options.modules.services.realityProxy = {
    enable = mkEnableOption "a VLESS Reality proxy whose clients leave through zapret";

    port = mkOption {
      type = port;
      default = 443;
      description = ''
        TCP port clients dial

        443 is where the site that Reality imitates answers, so the port and the
        handshake tell the same story. nftables redirects it to an unprivileged
        listener, so sing-box runs without any capability
      '';
    };

    probeCamouflage = mkOption {
      type = str;
      default = "www.google.com";
      example = "www.apple.com";
      description = ''
        Site that receives connections naming no client's camouflage

        A probe that sends an unknown server name, or none, is handed to this
        site and sees its real certificate. It must be the camouflage of at
        least one client
      '';
    };

    endpoint = mkOption {
      type = str;
      example = "seyhan.mooo.com";
      description = ''
        Host name or address that clients dial
        It goes into the profile that reality-link serves. A name is resolved on
        the client over DNS over HTTPS to the first entry of
        networking.nameservers before the tunnel is up, so the network the
        client sits on never sees it. It has no default, so a host that leaves
        it out fails to evaluate
        no default, so a host that leaves it out fails to evaluate
      '';
    };

    clientResolver = {
      address = mkOption {
        type = str;
        default = "127.0.0.53";
        example = "127.0.0.1";
        description = ''
          Loopback resolver that answers the DNS queries clients send through the
          tunnel

          Each client's queries leave from its own 127.0.0.x address, named after
          the client in /etc/hosts, so a resolver that logs by source address tells
          the devices apart
        '';
      };

      port = mkOption {
        type = port;
        default = 53;
        description = "Port of modules.services.realityProxy.clientResolver.address";
      };
    };

    nxdomainSuffixes = mkOption {
      type = listOf str;
      default = [];
      example = ["arpa"];
      description = ''
        Domain suffixes the server answers with NXDOMAIN itself

        Client queries for these names never reach
        modules.services.realityProxy.clientResolver, so they stay out of its log
        and statistics
      '';
    };

    handshakeResolver = {
      address = mkOption {
        type = str;
        default = "127.0.0.53";
        example = "127.0.0.1";
        description = ''
          Loopback resolver that finds the address of the site Reality imitates

          The server looks the site up for every handshake. A resolver that caches
          and keeps no query log, such as Unbound, keeps these lookups fast and out
          of the client resolver's log
        '';
      };

      port = mkOption {
        type = port;
        default = 53;
        description = "Port of modules.services.realityProxy.handshakeResolver.address";
      };
    };

    dashboard = {
      address = mkOption {
        type = str;
        default = "10.53.0.80";
        description = ''
          Address inside the tunnel that clients open over plain HTTP to reach the
          loopback service named by modules.services.realityProxy.dashboard.port

          The request never leaves the tunnel, so the Reality session encrypts it
        '';
      };

      port = mkOption {
        type = nullOr port;
        default = null;
        example = 8053;
        description = ''
          Loopback port served to clients at modules.services.realityProxy.dashboard.address
          on port 80, or null to keep every service of this machine closed to them
        '';
      };
    };

    bootstrapResolver = {
      address = mkOption {
        type = str;
        default = "1.1.1.1";
        description = ''
          DNS over HTTPS server a client asks for the endpoint before the tunnel is
          up, so the network it sits on never sees the name
        '';
      };

      serverName = mkOption {
        type = str;
        default = "cloudflare-dns.com";
        description = "TLS name of modules.services.realityProxy.bootstrapResolver.address";
      };
    };

    users = mkOption {
      type = attrsOf (submodule {
        options = {
          camouflage = mkOption {
            type = str;
            default = "www.google.com";
            example = "www.apple.com";
            description = ''
              Site whose TLS 1.3 handshake this client borrows

              It must speak TLS 1.3 with X25519 and stay reachable without DPI
              bypass. A probe that names this site is handed to it and sees its
              real certificate
            '';
          };

          fingerprint = mkOption {
            type = enum fingerprints;
            default = "safari";
            example = "chrome";
            description = ''
              Browser whose ClientHello the client imitates through uTLS

              Pick the browser the device ships with, so the handshake matches
              what the rest of its traffic looks like
            '';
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
      description = ''
        Clients allowed in, keyed by the name shown in the client app

        Each name gets its own UUID, made on first start under the state directory
        and kept out of the store. A name removed here loses its UUID on the next
        start. Run sudo reality-link with a name to hand its profile over
      '';
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = config.modules.services.zapret.enable;
        message = "Proxy clients would leave without DPI bypass. Enable modules.services.zapret or disable modules.services.realityProxy";
      }
      {
        assertion = all (name: match clientName name != null) (attrNames cfg.users);
        message = "A name in modules.services.realityProxy.users has a character other than letters, digits, spaces, dots, dashes and underscores, or starts or ends with a space. Rename the client";
      }
      {
        assertion = cfg.users != {};
        message = "modules.services.realityProxy has no clients, so nothing could ever connect. Add one under modules.services.realityProxy.users or disable the proxy";
      }
      {
        assertion = cfg.port != shared.servicePort;
        message = "modules.services.realityProxy.port is ${toString cfg.port}, the port sing-box itself listens on behind the redirect. Pick another public port";
      }
      {
        assertion = any (user: user.camouflage == cfg.probeCamouflage) (attrValues cfg.users);
        message = "modules.services.realityProxy.probeCamouflage is ${cfg.probeCamouflage}, which no client imitates, so probes would have nowhere to go. Set it to the camouflage of a client";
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
      wants = ["sing-box-reality-keys.service"];
      after = ["sing-box-reality-keys.service"];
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
        NoExecPaths = ["/"];
        NoNewPrivileges = true;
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

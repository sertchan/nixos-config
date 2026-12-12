{
  config,
  lib,
  ...
}: let
  inherit (builtins) attrNames attrValues match;
  inherit (lib.lists) all any;
  inherit (lib.modules) mkForce mkIf mkRemovedOptionModule;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.types) attrsOf enum port str submodule;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  bindCapability = "CAP_NET_BIND_SERVICE";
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
        TCP port the proxy listens on

        443 is where the site that Reality imitates answers, so the port and the
        handshake tell the same story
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
        AmbientCapabilities = mkForce ["" bindCapability];
        CapabilityBoundingSet = mkForce ["" bindCapability];
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RestrictAddressFamilies = "AF_INET AF_INET6 AF_NETLINK AF_UNIX";
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = "@system-service";
        UMask = "0077";
      };
    };

    networking = {
      firewall.allowedTCPPorts = [cfg.port];

      nftables = {
        tables.reality-proxy = {
          family = "inet";
          content = ''
            chain input {
              type filter hook input priority filter - 1; policy accept;
              iifname "lo" tcp dport ${toString cfg.port} reject with tcp reset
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

{
  config,
  lib,
  ...
}: let
  inherit (lib.lists) unique;
  inherit (lib.modules) mkForce mkIf mkRemovedOptionModule;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) listOf port str strMatching;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  bindCapability = "CAP_NET_BIND_SERVICE";
in {
  imports = [
    (mkRemovedOptionModule ["modules" "services" "wireguardServer"] ''
      Removed, because WireGuard has no obfuscation and DPI recognises its
      handshake. Clients connect through modules.services.realityProxy, which
      also leaves through zapret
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

    camouflage = mkOption {
      type = str;
      default = "www.apple.com";
      description = ''
        Site whose TLS 1.3 handshake Reality borrows

        It must speak TLS 1.3 with X25519 and stay reachable without DPI bypass.
        A probe that is not a known client is handed to this site and sees its real
        certificate
      '';
    };

    endpoint = mkOption {
      type = str;
      example = "seyhan.mooo.com";
      description = ''
        Host name or address that clients dial

        It goes into the profile that reality-link serves. A name is resolved on
        the client through its system resolver before the tunnel is up. It has
        no default, so a host that leaves it out fails to evaluate
      '';
    };

    users = mkOption {
      type = listOf (strMatching "[A-Za-z0-9_-]+");
      default = [];
      example = ["phone" "tablet"];
      description = ''
        Names of the clients allowed in

        Each name gets its own UUID, made on first start under the state directory
        and kept out of the store. Run sudo reality-link with a name to get its link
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
        assertion = unique cfg.users == cfg.users;
        message = "modules.services.realityProxy.users names a client twice. Give each client one entry";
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

      nftables.tables.reality-proxy-loopback = {
        family = "inet";
        content = ''
          chain input {
            type filter hook input priority filter - 1; policy accept;
            iifname "lo" tcp dport ${toString cfg.port} reject with tcp reset
          }
        '';
      };
    };
  };
}

{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (builtins) attrValues length;
  inherit (lib.attrsets) mapAttrsToList;
  inherit (lib.lists) unique;
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkIf;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.strings) concatStrings;
  inherit (lib.types) attrsOf ints oneOf port singleLineStr str strMatching submodule;

  cfg = config.modules.services.wireguardServer;
  shared = import ./shared.nix {inherit config lib;};

  dnsPort = 53;
  socket = "/run/amneziawg/${cfg.interface}.sock";
  peerIds = map (peer: peer.id) (attrValues cfg.peers);
  inherit (cfg) obfuscation;
  handshakePaddingDifference = 56;

  serverConfig = pkgs.writeText "${cfg.interface}.conf" (''
      [Interface]
      ListenPort = ${toString cfg.port}
      ${shared.obfuscationLines}
    ''
    + concatStrings (mapAttrsToList (_: peer: ''

        [Peer]
        PublicKey = ${peer.publicKey}
        AllowedIPs = ${shared.peerAddress peer}/32
      '')
      cfg.peers));

  createKey = pkgs.writeShellApplication {
    name = "amneziawg-key";
    runtimeInputs = [pkgs.amneziawg-tools];
    text = ''
      key=${shared.privateKeyFile}
      [ -s "$key" ] && exit 0
      umask 077
      awg genkey >"$key.new"
      mv -f "$key.new" "$key"
    '';
  };

  configure = pkgs.writeShellApplication {
    name = "amneziawg-configure";
    runtimeInputs = with pkgs; [amneziawg-tools coreutils iproute2];
    text = ''
      for _ in $(seq 100); do
        [ -S ${socket} ] && break
        sleep 0.1
      done
      awg setconf ${cfg.interface} ${serverConfig}
      awg set ${cfg.interface} private-key ${shared.privateKeyFile}
      ip address replace ${shared.serverAddress}/${toString shared.prefixLength} dev ${cfg.interface}
      ip link set ${cfg.interface} up
    '';
  };

  daemonCapabilities = "CAP_NET_ADMIN CAP_NET_BIND_SERVICE";

  peerOptions = {
    options = {
      id = mkOption {
        type = ints.between 2 254;
        example = 2;
        description = ''
          Last octet of the peer address inside modules.services.wireguardServer.addressPrefix

          The server holds 1, so peers start at 2
        '';
      };

      publicKey = mkOption {
        type = singleLineStr;
        example = "xTIBA5rboUvnH4htodjb6e697QjLERt1NAB4mZqp8Dg=";
        description = ''
          Base64 public key of the peer

          wg-peer prints it together with the QR code. The private key stays on the device
        '';
      };
    };
  };
in {
  options.modules.services.wireguardServer = {
    enable = mkEnableOption "an AmneziaWG server in userspace that routes its clients through zapret";

    interface = mkOption {
      type = str;
      default = "wg0";
      description = "Name of the tunnel interface";
    };

    port = mkOption {
      type = port;
      default = 443;
      description = ''
        UDP port the server listens on

        443 is where HTTP/3 lives, so it matches the QUIC Initial that I1 sends
      '';
    };

    addressPrefix = mkOption {
      type = strMatching "([0-9]{1,3}\\.){2}[0-9]{1,3}";
      default = "10.77.0";
      description = ''
        First three octets of the /24 tunnel network

        The server takes .1 and answers DNS there. Each peer takes .id
      '';
    };

    endpoint = mkOption {
      type = str;
      example = "192.168.1.187";
      description = ''
        Host name or address that clients dial

        It goes into the client config that wg-peer prints. It has no default, so
        a host that leaves it out fails to evaluate
      '';
    };

    obfuscation = mkOption {
      type = attrsOf (oneOf [ints.unsigned str]);
      default = import ./obfuscation.nix {inherit lib;};
      defaultText = literalExpression "import ./obfuscation.nix {inherit lib;}";
      description = ''
        AmneziaWG interface settings that both ends must share

        The default sends a QUIC Initial before each handshake through I1, so the
        start of a session looks like HTTP/3. S1, S2 and H1 to H4 hide the
        WireGuard handshake sizes and message types. wg-peer copies every entry
        into the client config
      '';
    };

    peers = mkOption {
      type = attrsOf (submodule peerOptions);
      default = {};
      example = {
        phone = {
          id = 2;
          publicKey = "xTIBA5rboUvnH4htodjb6e697QjLERt1NAB4mZqp8Dg=";
        };
      };
      description = ''
        Clients allowed into the tunnel, keyed by device name

        Run sudo wg-peer with a name and a free id to make a client and get the
        entry to add here
      '';
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = config.modules.services.zapret.enable;
        message = "Tunnel clients would leave without DPI bypass. Enable modules.services.zapret or disable modules.services.wireguardServer";
      }
      {
        assertion = length (unique peerIds) == length peerIds;
        message = "Two entries in modules.services.wireguardServer.peers share an id. Give each peer its own id";
      }
      {
        assertion = !(obfuscation ? S1 && obfuscation ? S2) || obfuscation.S1 + handshakePaddingDifference != obfuscation.S2;
        message = "With S1 + 56 equal to S2 the handshake initiation and response have the same size. Change S1 or S2 in modules.services.wireguardServer.obfuscation";
      }
    ];

    users = {
      users.amneziawg = {
        isSystemUser = true;
        inherit (shared) group;
        description = "AmneziaWG userspace daemon";
        shell = getExe' pkgs.shadow "nologin";
      };
      groups.amneziawg = {};
    };

    environment.systemPackages = [pkgs.amneziawg-tools];

    systemd.services."amneziawg-${cfg.interface}" = {
      description = "AmneziaWG userspace tunnel on ${cfg.interface}";
      wantedBy = ["multi-user.target"];
      wants = ["network-pre.target"];
      after = ["network-pre.target"];
      before = ["network.target"];
      environment.LOG_LEVEL = "error";
      serviceConfig = {
        User = shared.user;
        Group = shared.group;
        ExecStartPre = getExe createKey;
        ExecStart = "${getExe pkgs.amneziawg-go} --foreground ${cfg.interface}";
        ExecStartPost = getExe configure;
        Restart = "on-failure";
        StateDirectory = shared.stateDirectory;
        StateDirectoryMode = "0700";
        RuntimeDirectory = "amneziawg";
        RuntimeDirectoryMode = "0755";
        AmbientCapabilities = daemonCapabilities;
        CapabilityBoundingSet = daemonCapabilities;
        DeviceAllow = "/dev/net/tun rw";
        DevicePolicy = "closed";
        KeyringMode = "private";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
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
      networkmanager.unmanaged = [cfg.interface];

      nat = {
        enable = true;
        internalInterfaces = [cfg.interface];
      };

      firewall = {
        allowedUDPPorts = [cfg.port];
        filterForward = true;
        interfaces.${cfg.interface} = {
          allowedUDPPorts = [dnsPort];
          allowedTCPPorts = [dnsPort];
        };
      };
    };

    services.resolved.settings.Resolve.DNSStubListenerExtra = [shared.serverAddress];
  };
}

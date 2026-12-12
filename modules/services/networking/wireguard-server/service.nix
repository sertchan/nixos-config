{
  config,
  lib,
  ...
}: let
  inherit (builtins) attrValues length;
  inherit (lib.attrsets) mapAttrsToList;
  inherit (lib.lists) unique;
  inherit (lib.modules) mkIf;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) attrsOf ints port singleLineStr str strMatching submodule;

  cfg = config.modules.services.wireguardServer;
  shared = import ./shared.nix {inherit config;};

  dnsPort = 53;
  peerIds = map (peer: peer.id) (attrValues cfg.peers);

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
    enable = mkEnableOption "a WireGuard server that routes its clients through zapret";

    interface = mkOption {
      type = str;
      default = "wg0";
      description = "Name of the WireGuard interface";
    };

    port = mkOption {
      type = port;
      default = 51820;
      description = "UDP port the server listens on";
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
        message = "WireGuard clients would leave without DPI bypass. Enable modules.services.zapret or disable modules.services.wireguardServer";
      }
      {
        assertion = length (unique peerIds) == length peerIds;
        message = "Two entries in modules.services.wireguardServer.peers share an id. Give each peer its own id";
      }
    ];

    networking = {
      wireguard.interfaces.${cfg.interface} = {
        ips = ["${shared.serverAddress}/${toString shared.prefixLength}"];
        listenPort = cfg.port;
        generatePrivateKeyFile = true;
        inherit (shared) privateKeyFile;
        peers =
          mapAttrsToList (name: peer: {
            inherit name;
            inherit (peer) publicKey;
            allowedIPs = ["${shared.peerAddress peer}/32"];
          })
          cfg.peers;
      };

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

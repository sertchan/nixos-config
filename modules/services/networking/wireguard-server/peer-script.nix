{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (builtins) readFile;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.wireguardServer;
  shared = import ./shared.nix {inherit config;};

  makePeer = pkgs.writeShellApplication {
    name = "wg-peer";
    runtimeInputs = with pkgs; [coreutils qrencode wireguard-tools];
    text =
      ''
        server_key=${shared.privateKeyFile}
        endpoint=${cfg.endpoint}
        port=${toString cfg.port}
        address_prefix=${cfg.addressPrefix}
        dns=${shared.serverAddress}
        interface=${cfg.interface}
      ''
      + readFile ./wg-peer.sh;
  };
in
  mkIf cfg.enable {
    environment.systemPackages = [makePeer];
  }

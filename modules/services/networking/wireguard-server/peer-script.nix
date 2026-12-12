{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (builtins) readFile;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.wireguardServer;
  shared = import ./shared.nix {inherit config lib;};

  obfuscation = pkgs.writeText "amneziawg-obfuscation" shared.obfuscationLines;

  makePeer = pkgs.writeShellApplication {
    name = "wg-peer";
    runtimeInputs = with pkgs; [amneziawg-tools coreutils qrencode];
    text =
      ''
        server_key=${shared.privateKeyFile}
        endpoint=${cfg.endpoint}
        port=${toString cfg.port}
        address_prefix=${cfg.addressPrefix}
        dns=${shared.serverAddress}
        obfuscation=${obfuscation}
        unit=amneziawg-${cfg.interface}
      ''
      + readFile ./wg-peer.sh;
  };
in
  mkIf cfg.enable {
    environment.systemPackages = [makePeer];
  }

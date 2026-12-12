{
  config,
  lib,
}: let
  inherit (lib.attrsets) mapAttrsToList;
  inherit (lib.strings) concatLines;

  cfg = config.modules.services.wireguardServer;
  stateDirectory = "amneziawg";
in {
  inherit stateDirectory;
  serverAddress = "${cfg.addressPrefix}.1";
  prefixLength = 24;
  privateKeyFile = "/var/lib/${stateDirectory}/${cfg.interface}.key";
  user = config.users.users.amneziawg.name;
  group = config.users.groups.amneziawg.name;
  peerAddress = peer: "${cfg.addressPrefix}.${toString peer.id}";
  obfuscationLines = concatLines (mapAttrsToList (key: value: "${key} = ${toString value}") cfg.obfuscation);
}

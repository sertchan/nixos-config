{config}: let
  cfg = config.modules.services.wireguardServer;
in {
  serverAddress = "${cfg.addressPrefix}.1";
  prefixLength = 24;
  privateKeyFile = "/var/lib/wireguard/${cfg.interface}.key";
  peerAddress = peer: "${cfg.addressPrefix}.${toString peer.id}";
}

{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkForce mkIf;

  cfg = config.modules.services.pihole;
in {
  config = mkIf cfg.enable {
    networking = {
      nameservers = ["127.0.0.1:${toString cfg.port}"];
      networkmanager.dns = mkForce "none";
    };

    services.resolved.settings.Resolve = {
      DNSOverTLS = mkForce "false";
      DNSSEC = "false";
    };
  };
}

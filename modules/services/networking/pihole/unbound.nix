{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.pihole;

  loopbacks = ["127.0.0.1" "::1"];
  servedStaleSeconds = 86400;
in {
  config = mkIf cfg.enable {
    services.unbound = {
      enable = true;
      resolveLocalQueries = false;
      settings = {
        server = {
          interface = map (address: "${address}@${toString cfg.upstreamPort}") loopbacks;
          access-control = map (address: "${address} allow") loopbacks;
          hide-identity = true;
          hide-version = true;
          harden-dnssec-stripped = true;
          prefetch = true;
          prefetch-key = true;
          serve-expired = true;
          serve-expired-ttl = servedStaleSeconds;
          tls-system-cert = true;
        };
        forward-zone = [
          {
            name = ".";
            forward-tls-upstream = true;
            forward-addr = cfg.upstreams;
          }
        ];
      };
    };
  };
}

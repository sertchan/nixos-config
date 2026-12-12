{
  config,
  lib,
  ...
}: let
  inherit (lib.lists) head;
  inherit (lib.modules) mkForce mkIf;
  inherit (lib.strings) splitString;

  cfg = config.modules.services.pihole;

  loopbacks = ["127.0.0.1" "::1"];
  servedStaleSeconds = 86400;
  upstreamAddresses = map (upstream: head (splitString "@" upstream)) cfg.upstreams;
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

    systemd.services.unbound.serviceConfig = {
      AmbientCapabilities = mkForce [""];
      CapabilityBoundingSet = mkForce [""];
      DevicePolicy = "closed";
      IPAddressAllow = ["localhost"] ++ upstreamAddresses;
      IPAddressDeny = "any";
      KeyringMode = "private";
      LockPersonality = true;
      PrivateIPC = true;
      PrivateUsers = true;
      RemoveIPC = true;
      RestrictAddressFamilies = mkForce "AF_UNIX AF_INET AF_INET6";
      RestrictSUIDSGID = true;
      SystemCallErrorNumber = "EPERM";
      SystemCallFilter = mkForce ["@system-service" "~@privileged @resources"];
      UMask = "0077";
    };
  };
}

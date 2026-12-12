{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkForce mkIf;

  cfg = config.modules.services.pihole;

  loopbacks = ["127.0.0.1" "::1"];
  servedStaleSeconds = 86400;
  concurrentTcpQueries = 128;
  idleTcpReuseMilliseconds = 3000;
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
          aggressive-nsec = true;
          tcp-upstream = true;
          outgoing-num-tcp = concurrentTcpQueries;
          tcp-reuse-timeout = idleTcpReuseMilliseconds;
        };
      };
    };

    systemd.services.unbound.serviceConfig = {
      AmbientCapabilities = mkForce [""];
      CapabilityBoundingSet = mkForce [""];
      KeyringMode = "private";
      LockPersonality = true;
      PrivateIPC = true;
      PrivateUsers = true;
      RemoveIPC = true;
      RestrictSUIDSGID = true;
      SystemCallErrorNumber = "EPERM";
      SystemCallFilter = mkForce ["@system-service" "~@privileged @resources"];
      UMask = "0077";
    };
  };
}

{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkForce mkIf;

  cfg = config.modules.services.pihole;
  unbound = config.services.unbound;

  loopbacks = ["127.0.0.1" "::1"];
  hourSeconds = 3600;
  weekSeconds = 604800;
  servedStaleSeconds = weekSeconds;
  concurrentTcpQueries = 128;
  idleTcpReuseMilliseconds = 3000;
  authTcpQueryMilliseconds = 1200;

  unboundConfig = "/etc/unbound/unbound.conf";
  cacheDump = "${unbound.stateDir}/cache.dump";

  saveCache = pkgs.writeShellApplication {
    name = "unbound-cache-save";
    runtimeInputs = [unbound.package pkgs.coreutils];
    text = ''
      unbound-control -c ${unboundConfig} dump_cache >${cacheDump}.new
      mv ${cacheDump}.new ${cacheDump}
    '';
  };

  loadCache = pkgs.writeShellApplication {
    name = "unbound-cache-load";
    runtimeInputs = [unbound.package];
    text = ''
      if [ -s ${cacheDump} ]; then
        unbound-control -c ${unboundConfig} load_cache <${cacheDump}
      fi
    '';
  };
in {
  config = mkIf cfg.enable {
    services.unbound = {
      enable = true;
      resolveLocalQueries = false;
      localControlSocketPath = "/run/unbound/control.sock";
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
          serve-expired-reply-ttl = hourSeconds;
          cache-min-ttl = hourSeconds;
          cache-max-ttl = weekSeconds;
          msg-cache-size = "64m";
          rrset-cache-size = "128m";
          aggressive-nsec = true;
          deny-any = true;
          tcp-upstream = true;
          outgoing-num-tcp = concurrentTcpQueries;
          tcp-reuse-timeout = idleTcpReuseMilliseconds;
          tcp-auth-query-timeout = authTcpQueryMilliseconds;
        };
      };
    };

    systemd.services.unbound.serviceConfig = {
      ExecStartPost = ["-${getExe loadCache}"];
      ExecStop = ["-${getExe saveCache}"];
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

{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkForce mkIf;

  cfg = config.modules.services.pihole;
  unbound = config.services.unbound;

  loopbacks = ["127.0.0.1" "::1"];
  servedStaleSeconds = 86400;
  shortestHoldSeconds = 3600;
  staleReplySeconds = 30;
  negativeCacheSeconds = 60;
  workerThreads = 2;
  tcpIdleMs = 120000;
  outgoingTcpSlots = 32;

  unboundConfig = "/etc/unbound/unbound.conf";
  cacheDump = "${unbound.stateDir}/cache.dump";

  cacheTool =
    pkgs.runCommandLocal "unbound-cache" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "unbound-cache";

      UNBOUND_CONTROL_BIN = getExe' unbound.package "unbound-control";
      UNBOUND_CONFIG = unboundConfig;
      UNBOUND_CACHE_DUMP = cacheDump;
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/unbound-cache" ${./cache.rs}
    '';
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
          num-threads = workerThreads;
          so-reuseport = true;
          msg-cache-slabs = workerThreads;
          rrset-cache-slabs = workerThreads;
          infra-cache-slabs = workerThreads;
          key-cache-slabs = workerThreads;
          msg-cache-size = "16m";
          rrset-cache-size = "32m";
          outgoing-num-tcp = outgoingTcpSlots;
          tcp-idle-timeout = tcpIdleMs;
          edns-tcp-keepalive = true;
          minimal-responses = true;
          hide-identity = true;
          hide-version = true;
          harden-dnssec-stripped = true;
          prefetch = true;
          prefetch-key = true;
          serve-expired = true;
          serve-expired-ttl = servedStaleSeconds;
          serve-expired-reply-ttl = staleReplySeconds;
          serve-expired-client-timeout = 0;
          cache-min-ttl = shortestHoldSeconds;
          cache-max-negative-ttl = negativeCacheSeconds;
          aggressive-nsec = true;
          deny-any = true;
        };
        forward-zone = [
          {
            name = ".";
            forward-tls-upstream = true;
            forward-addr = map (address: "${address}@853#${cfg.upstream.host}") cfg.upstream.addresses;
          }
        ];
      };
    };

    systemd.services.unbound.serviceConfig = {
      ExecStartPost = ["-${getExe cacheTool} load"];
      ExecStop = ["-${getExe cacheTool} save"];
      AmbientCapabilities = mkForce [""];
      CapabilityBoundingSet = mkForce [""];
      KeyringMode = "private";
      Nice = -5;
      PrivateIPC = true;
      PrivateUsers = true;
      RemoveIPC = true;
      SystemCallErrorNumber = "EPERM";
      SystemCallFilter = mkForce ["@system-service" "~@privileged @resources"];
      UMask = "0077";
    };
  };
}

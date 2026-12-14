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
  servedStaleSeconds = 86400;
  shortestHoldSeconds = 3600;
  staleReplySeconds = 30;
  cloudflareName = "cloudflare-dns.com";
  cloudflareAddresses = ["1.1.1.1" "1.0.0.1" "2606:4700:4700::1111" "2606:4700:4700::1001"];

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
          serve-expired-reply-ttl = staleReplySeconds;
          serve-expired-client-timeout = 0;
          cache-min-ttl = shortestHoldSeconds;
          tls-cert-bundle = config.security.pki.caBundle;
          aggressive-nsec = true;
          deny-any = true;
        };
        forward-zone = [
          {
            name = ".";
            forward-tls-upstream = true;
            forward-addr = map (address: "${address}@853#${cloudflareName}") cloudflareAddresses;
          }
        ];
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

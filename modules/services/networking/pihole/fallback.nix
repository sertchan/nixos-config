{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe';
  inherit (lib.modules) mkIf;
  inherit (lib.strings) concatMapStringsSep;

  cfg = config.modules.services.pihole;
  unbound = config.services.unbound;

  loopbacks = ["127.0.0.1" "::1"];
  hourSeconds = 3600;
  shortestHoldSeconds = 6 * hourSeconds;
  longestHoldSeconds = 30 * 24 * hourSeconds;
  concurrentTcpQueries = 128;
  idleTcpReuseMilliseconds = 3000;
  authTcpQueryMilliseconds = 1200;

  blockedNameConfig = pkgs.writeText "unbound-tcp.conf" ''
    server:
      username: ""
      chroot: ""
      directory: "/var/lib/unbound-tcp"
      pidfile: ""
      use-syslog: no
      logfile: ""
      do-daemonize: no
    ${concatMapStringsSep "\n" (address: "  interface: ${address}@${toString cfg.blockedNamePort}") loopbacks}
    ${concatMapStringsSep "\n" (address: "  access-control: ${address} allow") loopbacks}
      trust-anchor-file: "${pkgs.dns-root-data}/root.key"
      hide-identity: yes
      hide-version: yes
      harden-dnssec-stripped: yes
      cache-min-ttl: ${toString shortestHoldSeconds}
      cache-max-ttl: ${toString longestHoldSeconds}
      msg-cache-size: 64m
      rrset-cache-size: 128m
      prefetch: yes
      prefetch-key: yes
      aggressive-nsec: yes
      deny-any: yes
      tcp-upstream: yes
      outgoing-num-tcp: ${toString concurrentTcpQueries}
      tcp-reuse-timeout: ${toString idleTcpReuseMilliseconds}
      tcp-auth-query-timeout: ${toString authTcpQueryMilliseconds}
  '';
in {
  config = mkIf cfg.enable {
    systemd.services.unbound-tcp = {
      description = "Unbound recursing over TCP for names the ISP blocks over UDP";
      after = ["network.target"];
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        ExecStart = "${getExe' unbound.package "unbound"} -d -c ${blockedNameConfig}";
        DynamicUser = true;
        StateDirectory = "unbound-tcp";
        Restart = "on-failure";
        CapabilityBoundingSet = [""];
        KeyringMode = "private";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateIPC = true;
        PrivateTmp = true;
        PrivateUsers = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectSystem = "strict";
        RemoveIPC = true;
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK"];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallErrorNumber = "EPERM";
        SystemCallFilter = ["@system-service" "~@privileged @resources"];
        UMask = "0077";
      };
    };
  };
}

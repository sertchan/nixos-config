{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.pihole;
  ftl = config.services.pihole-ftl;

  refreshLists = pkgs.writeShellApplication {
    name = "pihole-gravity-refresh";
    runtimeInputs = [ftl.piholePackage pkgs.procps pkgs.systemd];
    text = ''
      pihole -g
      kill -s SIGRTMIN "$(systemctl show --property MainPID --value pihole-ftl.service)"
    '';
  };
in {
  config = mkIf cfg.enable {
    systemd = {
      services.pihole-gravity = {
        description = "Refresh the Pi-hole blocklists";
        after = ["network-online.target" "pihole-ftl.service"];
        wants = ["network-online.target"];
        requires = ["pihole-ftl.service"];
        serviceConfig = {
          Type = "oneshot";
          User = ftl.user;
          Group = ftl.group;
          ExecStart = getExe refreshLists;
          ReadWritePaths = [ftl.configDirectory ftl.stateDirectory ftl.logDirectory];
          CapabilityBoundingSet = "";
          LockPersonality = true;
          NoNewPrivileges = true;
          PrivateDevices = true;
          PrivateIPC = true;
          PrivateTmp = true;
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectHome = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectSystem = "strict";
          RemoveIPC = true;
          RestrictAddressFamilies = "AF_UNIX AF_INET AF_INET6";
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          SystemCallArchitectures = "native";
          UMask = "0077";
        };
      };

      timers.pihole-gravity = {
        description = "Refresh the Pi-hole blocklists";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = "weekly";
          Persistent = true;
          RandomizedDelaySec = "1h";
        };
      };
    };
  };
}

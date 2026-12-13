{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (builtins) readFile;
  inherit (lib.lists) optionals;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (lib.strings) concatLines;

  cfg = config.modules.services.pihole;
  ftl = config.services.pihole-ftl;
  local = cfg.localLists;

  ftlUnit = "pihole-ftl.service";
  setupUnit = "pihole-ftl-setup.service";
  localMount = "/run/pihole-local-lists";
  hasLocalLists = local.directory != null;
  localBind.BindReadOnlyPaths = mkIf hasLocalLists ["${local.directory}:${localMount}"];
  declaredLists = pkgs.writeText "pihole-lists" (concatLines (map (list: list.url) ftl.lists));
  refreshLists = pkgs.writeShellApplication {
    name = "pihole-gravity-refresh";
    runtimeInputs = [ftl.piholePackage pkgs.procps pkgs.systemd];
    text = ''
      pihole -g
      kill -s SIGRTMIN "$(systemctl show --property MainPID --value ${ftlUnit})"
    '';
  };

  reconcileLists = pkgs.writeShellApplication {
    name = "pihole-lists";
    runtimeInputs = with pkgs; [coreutils curl gnugrep jq procps systemd ftl.piholePackage];
    text =
      ''
        api=http://127.0.0.1:${toString cfg.webPort}/api
        cli_pw=${ftl.configDirectory}/cli_pw
        declared=${declaredLists}
      ''
      + readFile ./lists.sh;
  };

  sandbox =
    localBind
    // {
      User = ftl.user;
      Group = ftl.group;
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
in {
  config = mkIf cfg.enable {
    services.pihole-ftl = {
      lists = map (file: {url = "file://${localMount}/${file}";}) (optionals hasLocalLists local.files);
    };

    systemd = {
      services = {
        pihole-ftl.serviceConfig = localBind;

        pihole-ftl-setup.serviceConfig = localBind;

        pihole-lists = {
          description = "Keep the Pi-hole blocklists equal to modules.services.pihole.lists and localLists";
          after = [ftlUnit setupUnit "network-online.target"];
          wants = ["network-online.target"];
          requires = [ftlUnit];
          wantedBy = ["multi-user.target"];
          restartTriggers = [declaredLists];
          serviceConfig =
            sandbox
            // {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = getExe reconcileLists;
            };
        };

        pihole-gravity = {
          description = "Refresh the Pi-hole blocklists";
          after = ["network-online.target" ftlUnit];
          wants = ["network-online.target"];
          requires = [ftlUnit];
          serviceConfig =
            sandbox
            // {
              Type = "oneshot";
              ExecStart = getExe refreshLists;
            };
        };
      };

      paths.pihole-gravity = mkIf hasLocalLists {
        description = "Refresh the Pi-hole blocklists when a local list changes";
        wantedBy = ["paths.target"];
        pathConfig.PathChanged = map (file: "${local.directory}/${file}") local.files;
      };

      timers = {
        pihole-gravity = {
          description = "Refresh the Pi-hole blocklists";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnCalendar = "daily";
            Persistent = true;
            RandomizedDelaySec = "1h";
          };
        };
      };
    };
  };
}

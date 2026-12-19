{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.lists) optionals;
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkForce mkIf;
  inherit (lib.strings) concatLines;

  cfg = config.modules.services.pihole;
  ftl = config.services.pihole-ftl;
  local = cfg.localLists;

  ftlUnit = "pihole-ftl.service";
  setupUnit = "pihole-ftl-setup.service";
  networkOnline = "network-online.target";
  localMount = "/run/pihole-local-lists";
  hasLocalLists = local.directory != null;
  localBind.BindReadOnlyPaths = mkIf hasLocalLists ["${local.directory}:${localMount}"];
  declaredLists = pkgs.writeText "pihole-lists" (concatLines (map (list: list.url) ftl.lists));

  mkRustTool = name: src: extraEnv:
    pkgs.runCommandLocal name (
      {
        nativeBuildInputs = [pkgs.gcc pkgs.rustc];
        meta.mainProgram = name;
      }
      // extraEnv
    ) ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/${name}" ${src}
    '';

  refreshLists = mkRustTool "pihole-gravity-refresh" ./gravity.rs {
    PIHOLE_BIN = getExe' ftl.piholePackage "pihole";
    SYSTEMCTL_BIN = getExe' pkgs.systemd "systemctl";
    KILL_BIN = getExe' pkgs.procps "kill";
    FTL_UNIT = ftlUnit;
  };

  reconcileLists = mkRustTool "pihole-lists" ./lists.rs {
    CURL_BIN = getExe pkgs.curl;
    JQ_BIN = getExe pkgs.jq;
    PIHOLE_BIN = getExe' ftl.piholePackage "pihole";
    SYSTEMCTL_BIN = getExe' pkgs.systemd "systemctl";
    KILL_BIN = getExe' pkgs.procps "kill";
    PIHOLE_API = "http://127.0.0.1:${toString cfg.webPort}/api";
    PIHOLE_CLI_PW = "${ftl.configDirectory}/cli_pw";
    PIHOLE_DECLARED_LISTS = "${declaredLists}";
    FTL_UNIT = ftlUnit;
  };

  sandbox =
    localBind
    // {
      User = ftl.user;
      Group = ftl.group;
      ReadWritePaths = [ftl.configDirectory ftl.stateDirectory ftl.logDirectory];
      CapabilityBoundingSet = "";
      DevicePolicy = "closed";
      KeyringMode = "private";
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateIPC = true;
      PrivateTmp = true;
      ProtectClock = true;
      ProtectControlGroups = true;
      ProtectHome = mkForce true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      ProtectSystem = "strict";
      RemoveIPC = true;
      RestrictAddressFamilies = mkForce "AF_UNIX AF_INET AF_INET6";
      RestrictNamespaces = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      SystemCallArchitectures = "native";
      SystemCallErrorNumber = "EPERM";
      SystemCallFilter = ["@system-service" "~@privileged @resources"];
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

        pihole-ftl-setup.serviceConfig =
          localBind
          // {
            CapabilityBoundingSet = "";
            KeyringMode = "private";
            PrivateIPC = true;
            ProtectClock = true;
            ProtectHome = mkForce true;
            ProtectHostname = true;
            ProtectKernelLogs = true;
            RemoveIPC = true;
            RestrictAddressFamilies = mkForce "AF_UNIX AF_INET AF_INET6";
            SystemCallArchitectures = "native";
            SystemCallErrorNumber = "EPERM";
            SystemCallFilter = ["@system-service" "~@privileged @resources"];
            UMask = "0077";
          };

        pihole-lists = {
          description = "Keep the Pi-hole blocklists equal to modules.services.pihole.lists and localLists";
          after = [ftlUnit setupUnit networkOnline];
          wants = [networkOnline];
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
          after = [networkOnline ftlUnit];
          wants = [networkOnline];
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

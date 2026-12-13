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
  blockedNameServers = "${ftl.stateDirectory}/blocked-names.conf";
  blockedNameResolver = "127.0.0.1#${toString cfg.blockedNamePort}";

  routeBlockedNames = pkgs.writeShellApplication {
    name = "pihole-blocked-names";
    runtimeInputs = with pkgs; [coreutils diffutils gnugrep gnused procps systemd];
    text = ''
      next=$(mktemp)
      ${getExe ftl.package} sqlite3 -readonly ${ftl.stateDirectory}/pihole-FTL.db \
        "SELECT DISTINCT domain FROM queries WHERE forward = '${blockedNameResolver}' AND timestamp > strftime('%s', 'now', '-${toString ftl.settings.database.maxDBdays} days') ORDER BY domain;" |
        grep -E '^[A-Za-z0-9._-]+\.[A-Za-z0-9-]+$' |
        sed -E 's/^(.*\.)?([^.]+\.(com|net|org|gov|edu|gen|bel|biz|info|tv|web|av|dr|pol|bbs|tel|name|k12|co|ac|or|ne|go)\.[a-z]{2})$/\2/; t; s/^.*\.([^.]+\.[^.]+)$/\1/' |
        sort -u |
        sed 's|.*|server=/&/${blockedNameResolver}|' >"$next" || true
      if cmp -s "$next" ${blockedNameServers}; then
        rm -f "$next"
        exit 0
      fi
      cat "$next" >${blockedNameServers}
      rm -f "$next"
      echo "$(wc -l <${blockedNameServers}) names now go straight to ${blockedNameResolver}"
      kill -s HUP "$(systemctl show --property MainPID --value ${ftlUnit})"
    '';
  };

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
      settings.misc.dnsmasq_lines = ["servers-file=${blockedNameServers}"];
    };

    systemd = {
      tmpfiles.rules = ["f ${blockedNameServers} 0600 ${ftl.user} ${ftl.group} -"];

      services = {
        pihole-ftl.serviceConfig = localBind;

        pihole-blocked-names = {
          description = "Send names the ISP blocks over UDP straight to the TCP Unbound";
          after = [ftlUnit];
          requires = [ftlUnit];
          serviceConfig =
            sandbox
            // {
              Type = "oneshot";
              ExecStart = getExe routeBlockedNames;
            };
        };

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
        pihole-blocked-names = {
          description = "Send names the ISP blocks over UDP straight to the TCP Unbound";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "5min";
            OnUnitActiveSec = "5min";
          };
        };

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

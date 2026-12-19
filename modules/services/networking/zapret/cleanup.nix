{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkForce mkIf;
  inherit (lib.strings) concatLines;

  cfg = config.modules.services.zapret;
  shared = import ./shared.nix {inherit config lib;};

  removeAged =
    pkgs.runCommandLocal "zapret-network-cleanup" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "zapret-network-cleanup";

      ZAPRET_STATE_DIR = shared.stateDir;
      ZAPRET_NETWORKS_DIR = shared.networksDir;
      ZAPRET_CURRENT_DIR = shared.currentDir;
      ZAPRET_ACTIVITY_DIR = shared.activityDir;
      ZAPRET_OFFLINE_NETWORK = shared.offlineNetwork;
      ZAPRET_ADDED_INDEX = shared.addedIndex;
      ZAPRET_NAME_FILE = shared.nameFile;
      ZAPRET_HOSTLISTS = concatLines shared.hostlistNames;
      ZAPRET_RETENTION_DAYS = toString shared.retentionDays;
      ZAPRET_IDLE_DAYS = toString shared.idleDays;
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/zapret-network-cleanup" ${./cleanup.rs}
    '';
in
  mkIf cfg.enable {
    systemd = {
      services.zapret-network-cleanup = {
        description = "Remove aged zapret hostlist entries and unused networks";
        serviceConfig =
          shared.helperHardening
          // {
            Type = "oneshot";
            ExecStart = getExe removeAged;
            ExecStartPost = ["-+${getExe' pkgs.systemd "systemctl"} kill --kill-whom=main --signal=HUP nfqws2@default.service"];
            PrivateNetwork = true;
            RestrictAddressFamilies = mkForce "AF_UNIX";
          };
      };

      timers.zapret-network-cleanup = {
        description = "Remove aged zapret hostlist entries and unused networks";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = shared.cleanupSchedule;
          Persistent = true;
          RandomizedDelaySec = "5m";
        };
      };
    };
  }

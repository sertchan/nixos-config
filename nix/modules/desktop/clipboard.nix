{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe getExe';

  historyItemLimit = 100;
  maximumSelectionBytes = 16 * 1024 * 1024;
  passwordManagerMimeFilter = "^(?!x-kde-passwordManagerHint).+";
  sessionTarget = "graphical-session.target";
  sessionUnit = {
    wantedBy = [sessionTarget];
    after = [sessionTarget];
    partOf = [sessionTarget];
    unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
  };
  restartPolicy = {
    Restart = "on-failure";
    RestartSec = 5;
  };
in {
  environment.variables.CLIPHIST_DB_PATH = "$XDG_RUNTIME_DIR/cliphist/db";

  systemd.user.services = {
    cliphist =
      sessionUnit
      // {
        description = "Clipboard history service";
        serviceConfig =
          restartPolicy
          // {
            Environment = ["CLIPHIST_DB_PATH=%t/cliphist/db"];
            RuntimeDirectory = "cliphist";
            RuntimeDirectoryMode = "0700";
            UMask = "0077";
            ExecStartPre = "${getExe' pkgs.coreutils "rm"} -f %C/cliphist/db";
            ExecStart = "${getExe' pkgs.wl-clipboard-rs "wl-paste"} --watch ${getExe pkgs.cliphist} -max-items ${toString historyItemLimit} store";
          };
      };
    wl-clip-persist =
      sessionUnit
      // {
        description = "Persistent clipboard for Wayland";
        serviceConfig =
          restartPolicy
          // {
            ExecStart = "${getExe pkgs.wl-clip-persist} --clipboard regular --all-mime-type-regex '${passwordManagerMimeFilter}' --selection-size-limit ${toString maximumSelectionBytes}";
          };
      };
  };
}

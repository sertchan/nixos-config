{
  pkgs,
  lib,
  ...
}: let
  inherit (lib.meta) getExe;

  sessionTarget = "graphical-session.target";
in {
  services.gvfs.enable = true;

  systemd.user.services.udiskie = {
    description = "Automounter for removable media";
    wantedBy = [sessionTarget];
    after = [sessionTarget];
    partOf = [sessionTarget];
    serviceConfig = {
      ExecStart = getExe pkgs.udiskie;
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}

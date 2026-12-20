{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe';
  inherit (lib.strings) escapeShellArg;
  inherit (pkgs) niri;

  user = config.users.users.${config.modules.system.mainUser};

  importWholeEnvironment = "systemctl --user import-environment";
  importNamedEnvironment = "${importWholeEnvironment} $(awk 'BEGIN{for (name in ENVIRON) if (name != \"AWKPATH\" && name != \"AWKLIBPATH\") print name}')";
in {
  programs.niri = {
    enable = true;
    package = pkgs.symlinkJoin {
      inherit (niri) pname version meta;
      paths = [niri];
      passthru = {inherit (niri) providedSessions;};
      postBuild = ''
        rm "$out/bin/niri-session"
        cp ${getExe' niri "niri-session"} "$out/bin/niri-session"
        substituteInPlace "$out/bin/niri-session" \
          --replace-fail ${escapeShellArg importWholeEnvironment} ${escapeShellArg importNamedEnvironment}
      '';
    };
  };

  security.soteria.enable = true;

  environment = {
    systemPackages = with pkgs; [xwayland-satellite];
    loginShellInit = ''
      if [ "$USER" != "root" ] && [ "$(id -u)" -ne 0 ] && [ -z "$WAYLAND_DISPLAY" ] && [ -z "$DISPLAY" ] && { [ "$XDG_VTNR" = "1" ] || [ "$(tty)" = "/dev/tty1" ]; }; then
        exec niri-session -l
      fi
    '';
    sessionVariables = {NIXOS_OZONE_WL = "1";};
  };

  systemd = let
    stopTimeouts = {
      DefaultTimeoutStopSec = "15s";
      DefaultTimeoutAbortSec = "15s";
    };
  in {
    settings.Manager = stopTimeouts;
    user.settings.Manager = stopTimeouts;
    tmpfiles.settings."screenshots"."${user.home}/Pictures/Screenshots".d = {
      mode = "0700";
      user = user.name;
      group = config.users.groups.${user.group}.name;
    };
  };
}

{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.lists) optionals;

  sys = config.modules.system;
in {
  users = {
    defaultUserShell = pkgs.zsh;
    users.${sys.mainUser} = {
      isNormalUser = true;
      linger = true;
      extraGroups =
        ["wheel"]
        ++ optionals config.networking.networkmanager.enable ["networkmanager"];
    };
  };
}

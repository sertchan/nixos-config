{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
  inherit (lib.lists) optionals;

  sys = config.modules.system;
in {
  users = {
    defaultUserShell = pkgs.zsh;
    users = genAttrs sys.users (name: {
      isNormalUser = true;
      linger = name == sys.mainUser;
      extraGroups =
        optionals (name == sys.mainUser) ["wheel"]
        ++ optionals config.networking.networkmanager.enable ["networkmanager"];
    });
  };
}

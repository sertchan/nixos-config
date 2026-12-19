{
  config,
  pkgs,
  ...
}: let
  sys = config.modules.system;
in {
  users = {
    defaultUserShell = pkgs.zsh;
    users.${sys.mainUser} = {
      isNormalUser = true;
      linger = true;
      extraGroups = [
        "wheel"
        "networkmanager"
      ];
    };
  };
}

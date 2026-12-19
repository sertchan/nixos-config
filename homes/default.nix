{
  config,
  lib,
  ...
}: let
  inherit (builtins) pathExists;
  inherit (lib.attrsets) optionalAttrs;

  user = config.modules.system.mainUser;
  userDir = ./. + "/${user}";
in {
  home-manager = {
    verbose = true;
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "backup";
    sharedModules = [{programs.home-manager.enable = true;}];
    users = optionalAttrs (pathExists userDir) {${user} = userDir;};
  };
}

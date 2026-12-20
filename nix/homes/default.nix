{
  config,
  lib,
  rust,
  ...
}: let
  inherit (builtins) filter pathExists;
  inherit (lib.attrsets) genAttrs;

  homeUsers = filter (user: pathExists (./. + "/${user}")) config.modules.system.users;
in {
  home-manager = {
    verbose = true;
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = {inherit rust;};
    backupFileExtension = "backup";
    sharedModules = [{programs.home-manager.enable = true;}];
    users = genAttrs homeUsers (user: ./. + "/${user}");
  };
}

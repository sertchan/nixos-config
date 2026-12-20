{
  config,
  lib,
  rust,
  ...
}: let
  inherit (builtins) filter pathExists;
  inherit (lib.attrsets) genAttrs;
  inherit (lib.modules) mkForce;

  homeUsers = filter (user: pathExists (./. + "/${user}")) config.modules.system.users;
in {
  home-manager = {
    verbose = true;
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = {inherit rust;};
    backupFileExtension = "backup";
    sharedModules = [
      ({osConfig, ...}: {
        home = {
          fileActivator = "putter";
          stateVersion = osConfig.system.stateVersion;
        };
        manual = {
          html.enable = false;
          json.enable = false;
          manpages.enable = false;
        };
        programs.home-manager.enable = true;
        xdg.portal.enable = mkForce false;
      })
    ];
    users = genAttrs homeUsers (user: ./. + "/${user}");
  };
}

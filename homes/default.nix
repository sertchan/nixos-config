_: {
  home-manager = {
    verbose = true;
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "backup";
    sharedModules = [{programs.home-manager.enable = true;}];
    users = {"seyhan" = ./seyhan;};
  };
}

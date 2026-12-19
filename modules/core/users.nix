{pkgs, ...}: {
  users = {
    defaultUserShell = pkgs.zsh;
    users.seyhan = {
      isNormalUser = true;
      linger = true;
      extraGroups = [
        "wheel"
        "networkmanager"
      ];
    };
  };
}

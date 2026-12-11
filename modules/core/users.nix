{pkgs, ...}: {
  users = {
    defaultUserShell = pkgs.zsh;
    users.seyhan = {
      isNormalUser = true;
      linger = true;
      shell = pkgs.zsh;
      extraGroups = [
        "wheel"
        "networkmanager"
      ];
    };
  };
}

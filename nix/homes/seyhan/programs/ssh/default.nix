_: {
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings."*" = {
      AddKeysToAgent = "no";
      Compression = false;
      ControlMaster = "no";
      ControlPath = "~/.ssh/master-%r@%n:%p";
      ControlPersist = "no";
      ForwardAgent = false;
      HashKnownHosts = true;
      ServerAliveCountMax = 3;
      ServerAliveInterval = 60;
      UserKnownHostsFile = "~/.ssh/known_hosts";
    };
  };
}

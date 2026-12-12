{
  imports = [
    ./system.nix
    ./tlp.nix
  ];

  networking.hostName = "arda-nirvana";
  time.timeZone = "Europe/Istanbul";

  modules = {
    device = {
      hasBluetooth = true;
      hasSound = true;
      wirelessInterface = "wlp0s20f3";
      wiredInterface = "enp6s0";
    };

    services = {
      signedUpgrade = {
        enable = true;
        repository = "https://github.com/sertchan/nixos-config.git";
        fingerprint = "74D1EBA78DFCCE3A9E5933A425BB04A414B35B1C";
        operator = "seyhan";
      };
      zapret.enable = true;
      wireguardServer = {
        enable = true;
        endpoint = "192.168.1.187";
        peers.phone = {
          id = 2;
          publicKey = "5xKXmQX+7mGA5a8n3oMD9QhB23cERON0qQ+P1K9T4Ec=";
        };
      };
    };

    system = {
      audio.enable = true;
      bluetooth.enable = true;
    };
  };

  system.stateVersion = "24.11";
}

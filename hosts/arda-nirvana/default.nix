{config, ...}: {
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
      pihole = {
        enable = true;
        hiddenDomains = ["\\.arpa$"];
        localLists = {
          directory = "/home/seyhan/sertchan/stella/lists";
          files = map (list: "${list}/domains.txt") [
            "standard/ads"
            "standard/tracking"
            "standard/telemetry"
            "standard/unsorted"
            "aggressive/ads"
            "aggressive/tracking"
            "aggressive/telemetry"
            "aggressive/first-party-telemetry"
            "aggressive/unsorted"
          ];
        };
      };
      realityProxy = {
        enable = true;
        endpoint = "seyhan.mooo.com";
        clientResolver = {
          address = "127.0.0.1";
          inherit (config.modules.services.pihole) port;
        };
        nxdomainSuffixes = ["arpa"];
        handshakeResolver = {
          address = "127.0.0.1";
          port = config.modules.services.pihole.upstreamPort;
        };
        dashboard.port = config.modules.services.pihole.webPort;
        users = {
          "Arda iPhone 13" = {};
          "Arda iPad Pro 11-inch M5" = {};
          "Arda Galaxy Tab S9 Ultra" = {
            fingerprint = "chrome";
          };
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

{config, ...}: let
  loopback = "127.0.0.1";
  user = "seyhan";

  inherit (config.modules.services) pihole;

  t3Client.allowedForwards = ["t3code"];
in {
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

    profiles.turkTelekom.enable = true;

    services = {
      stella = {
        enable = true;
        inherit user;
      };
      wireshark = {
        enable = true;
        users = [user];
      };
      signedUpgrade = {
        enable = true;
        repository = "https://github.com/sertchan/nixos-config.git";
        fingerprint = "74D1EBA78DFCCE3A9E5933A425BB04A414B35B1C";
        operator = user;
      };
      pihole = {
        enable = true;
        hiddenDomains = ["\\.arpa$"];
        localLists = {
          directory = "${config.users.users.${user}.home}/sertchan/stella/lists";
          files = map (list: "adblock/${list}.txt") [
            "ads"
            "tracking"
            "telemetry"
            "first-party-telemetry"
            "unknown"
          ];
        };
      };
      trafficShaping = {
        enable = true;
        interface = config.modules.device.wirelessInterface;
        uploadKbit = 19000;
        burstBytes = 2500000;
        peakKbit = 36000;
      };
      realityProxy = {
        enable = true;
        endpoint = "seyhan.mooo.com";
        website.enable = true;
        clientResolver = {
          address = loopback;
          inherit (pihole) port;
        };
        nxdomainSuffixes = ["arpa"];
        handshakeResolver = {
          address = loopback;
          port = pihole.upstreamPort;
        };
        localForwards = {
          pihole = {
            address = "10.53.0.80";
            tunnelPort = 80;
            targetPort = pihole.webPort;
          };
          t3code = {
            address = "10.53.0.81";
            tunnelPort = 3773;
            targetPort = 3773;
            restricted = true;
          };
        };
        users = {
          "Arda iPhone 13" = t3Client;
          "Arda iPad Pro 11-inch M5" = t3Client;
          "Arda Galaxy Tab S9 Ultra" = t3Client // {fingerprint = "chrome";};
        };
      };
    };

    system = {
      audio.enable = true;
      bluetooth.enable = true;
    };
  };

  system.stateVersion = "27.05";
}

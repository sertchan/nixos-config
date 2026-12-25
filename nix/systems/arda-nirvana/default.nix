{config, ...}: let
  loopback = "127.0.0.1";
  user = "seyhan";

  inherit (config.modules.services) pihole;

  ownDevice.allowedForwards = ["cudy" "t3code" "valetudo"];
in {
  imports = [
    ./system.nix
    ./tlp.nix
  ];

  time.timeZone = "Europe/Istanbul";

  modules = {
    device = {
      hasBluetooth = true;
      hasSound = true;
      wirelessInterface = "wlp0s20f3";
      wiredInterface = "enp6s0";
    };

    profiles.isp.turkTelekom.enable = true;

    services = {
      stella.enable = true;
      wireshark = {
        enable = true;
        users = [user];
      };
      signedUpgrade = {
        enable = true;
        repository = "https://github.com/sertchan/nixos-config.git";
        fingerprint = "74D1EBA78DFCCE3A9E5933A425BB04A414B35B1C";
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
        downloadKbit = 92000;
      };
      realityProxy = {
        enable = true;
        endpoint = "seyhan.mooo.com";
        addressStrategy = "ipv4_only";
        website = {
          enable = true;
          title = user;
        };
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
          cudy = {
            proxyPort = 8090;
            address = "10.53.0.82";
            tunnelPort = 80;
            targetAddress = "192.168.10.1";
            targetPort = 80;
            restricted = true;
          };
          valetudo = {
            address = "10.53.0.83";
            tunnelPort = 80;
            targetAddress = "192.168.10.60";
            targetPort = 80;
            restricted = true;
          };
        };
        users = {
          "Arda iPhone 13" = ownDevice;
          "Arda iPad Pro 11-inch M5" = ownDevice;
          "Arda Galaxy Tab S9 Ultra" = ownDevice // {fingerprint = "chrome";};
        };
      };
    };

    system = {
      mainUser = user;
      audio.enable = true;
      bluetooth.enable = true;
    };
  };

  system.stateVersion = "27.05";
}

{
  inputs,
  freePkgsFor,
  pkgsFor,
  rust,
}: let
  inherit (builtins) attrValues;

  mkHost = import ./mk-host.nix {inherit inputs freePkgsFor pkgsFor rust;};

  modulePath = ../modules;

  core = [
    (modulePath + /options/device.nix)
    (modulePath + /options/system.nix)
    (modulePath + /options/style.nix)
    (modulePath + /core)
  ];

  services = {
    pihole = modulePath + /services/networking/pihole;
    realityProxy = modulePath + /services/networking/reality-proxy;
    signedUpgrade = modulePath + /services/signed-upgrade;
    stella = modulePath + /services/stella;
    trafficShaping = modulePath + /services/networking/traffic-shaping.nix;
    wireshark = modulePath + /services/networking/wireshark.nix;
    zapret = modulePath + /services/networking/zapret;
  };

  profiles = {
    headless = modulePath + /profiles/headless.nix;
    turkTelekom = modulePath + /profiles/isp/turk-telekom.nix;
  };

  desktop = [
    inputs.home-manager.nixosModules.home-manager
    ../homes
    (modulePath + /desktop)
  ];

  hardware = {
    intelGpu = modulePath + /hardware/intel-gpu.nix;
    intelWifi = modulePath + /hardware/intel-wifi.nix;
  };
in {
  arda-nirvana = mkHost "arda-nirvana" {
    allowUnfree = true;
    layers = [
      core
      (attrValues services)
      [profiles.turkTelekom]
      desktop
      [
        hardware.intelGpu
        hardware.intelWifi
      ]
    ];
  };
}

{inputs}: let
  inherit (inputs.nixpkgs.lib) nixosSystem;

  modulePath = ../modules;
  deviceOptions = modulePath + /options/device.nix;
  systemOptions = modulePath + /options/system.nix;
  styleOptions = modulePath + /options/style.nix;
  core = modulePath + /core;
  desktop = modulePath + /desktop;

  bluetooth = modulePath + /hardware/bluetooth.nix;
  intelGpu = modulePath + /hardware/intel-gpu.nix;

  coredump = modulePath + /services/coredump.nix;
  hostMetrics = modulePath + /services/host-metrics;
  signedUpgrade = modulePath + /services/signed-upgrade;
  pihole = modulePath + /services/networking/pihole;
  wireshark = modulePath + /services/networking/wireshark.nix;
  zapret = modulePath + /services/networking/zapret;
  realityProxy = modulePath + /services/networking/reality-proxy;
  trafficShaping = modulePath + /services/networking/traffic-shaping.nix;

  homeManager = inputs.home-manager.nixosModules.home-manager;
  homes = ../homes;
in {
  arda-nirvana = nixosSystem {
    system = "x86_64-linux";
    specialArgs = {inherit inputs;};
    modules = [
      deviceOptions
      systemOptions
      styleOptions

      homeManager
      homes

      core
      desktop

      bluetooth
      intelGpu

      coredump
      hostMetrics
      signedUpgrade
      pihole
      wireshark
      zapret
      realityProxy
      trafficShaping

      ./arda-nirvana
    ];
  };
}

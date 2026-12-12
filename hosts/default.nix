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
  signedUpgrade = modulePath + /services/signed-upgrade;
  dnsContentBlocking = modulePath + /services/networking/dns-content-blocking.nix;
  wireshark = modulePath + /services/networking/wireshark.nix;
  zapret = modulePath + /services/networking/zapret;
  wireguardServer = modulePath + /services/networking/wireguard-server;
  realityProxy = modulePath + /services/networking/reality-proxy;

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
      signedUpgrade
      dnsContentBlocking
      wireshark
      zapret
      wireguardServer
      realityProxy

      ./arda-nirvana
    ];
  };
}

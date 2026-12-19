{inputs}: let
  inherit (inputs.nixpkgs.lib) nixosSystem;

  modulePath = ../modules;

  options = [
    (modulePath + /options/device.nix)
    (modulePath + /options/system.nix)
    (modulePath + /options/style.nix)
  ];

  base = [
    inputs.home-manager.nixosModules.home-manager
    ../homes
    (modulePath + /core)
    (modulePath + /desktop)
    (modulePath + /services/coredump.nix)
  ];

  profiles = [
    (modulePath + /profiles/turk-telekom.nix)
  ];

  services = [
    (modulePath + /services/signed-upgrade)
    (modulePath + /services/stella)
    (modulePath + /services/networking/ipv4-only.nix)
    (modulePath + /services/networking/pihole)
    (modulePath + /services/networking/wireshark.nix)
    (modulePath + /services/networking/zapret)
    (modulePath + /services/networking/reality-proxy)
    (modulePath + /services/networking/traffic-shaping.nix)
  ];

  commonModules = options ++ base ++ profiles ++ services;

  bluetooth = modulePath + /hardware/bluetooth.nix;
  intelGpu = modulePath + /hardware/intel-gpu.nix;
  intelWifi = modulePath + /hardware/intel-wifi.nix;
in {
  arda-nirvana = nixosSystem {
    system = "x86_64-linux";
    specialArgs = {inherit inputs;};
    modules =
      commonModules
      ++ [
        bluetooth
        intelGpu
        intelWifi
        ./arda-nirvana
      ];
  };
}

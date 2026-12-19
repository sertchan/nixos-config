{inputs}: let
  inherit (inputs.nixpkgs.lib) nixosSystem;

  modulePath = ../modules;

  base = [
    (modulePath + /options/device.nix)
    (modulePath + /options/system.nix)
    (modulePath + /options/style.nix)
    (modulePath + /core)
    (modulePath + /services/coredump.nix)
    (modulePath + /profiles/turk-telekom.nix)
    (modulePath + /services/signed-upgrade)
    (modulePath + /services/stella)
    (modulePath + /services/networking/ipv4-only.nix)
    (modulePath + /services/networking/pihole)
    (modulePath + /services/networking/wireshark.nix)
    (modulePath + /services/networking/zapret)
    (modulePath + /services/networking/reality-proxy)
    (modulePath + /services/networking/traffic-shaping.nix)
  ];

  desktop = [
    inputs.home-manager.nixosModules.home-manager
    ../homes
    (modulePath + /desktop)
  ];

  hardware = {
    bluetooth = modulePath + /hardware/bluetooth.nix;
    intelGpu = modulePath + /hardware/intel-gpu.nix;
    intelWifi = modulePath + /hardware/intel-wifi.nix;
  };
in {
  arda-nirvana = nixosSystem {
    system = "x86_64-linux";
    specialArgs = {inherit inputs;};
    modules =
      base
      ++ desktop
      ++ [
        hardware.bluetooth
        hardware.intelGpu
        hardware.intelWifi
        ./arda-nirvana
      ];
  };
}

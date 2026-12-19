{
  inputs,
  rust,
}: let
  inherit (inputs.nixpkgs.lib) nixosSystem;

  modulePath = ../modules;

  core = [
    (modulePath + /options/device.nix)
    (modulePath + /options/system.nix)
    (modulePath + /options/style.nix)
    (modulePath + /core)
  ];

  services = [
    (modulePath + /services/signed-upgrade)
    (modulePath + /services/stella)
    (modulePath + /services/networking/pihole)
    (modulePath + /services/networking/wireshark.nix)
    (modulePath + /services/networking/zapret)
    (modulePath + /services/networking/reality-proxy)
    (modulePath + /services/networking/traffic-shaping.nix)
  ];

  profiles = [
    (modulePath + /profiles/isp/turk-telekom.nix)
  ];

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
  arda-nirvana = nixosSystem {
    specialArgs = {inherit inputs rust;};
    modules =
      core
      ++ services
      ++ profiles
      ++ desktop
      ++ [
        hardware.intelGpu
        hardware.intelWifi
        ./arda-nirvana
      ];
  };
}

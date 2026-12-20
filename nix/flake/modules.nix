{
  inputs,
  rust,
}: let
  modulePath = ../modules;

  optionsDevice = modulePath + /options/device.nix;
  optionsSystem = modulePath + /options/system.nix;

  rustArg = {
    key = "nixos-config:rust-arg";
    _module.args.rust = rust;
  };

  bundle = imports: {
    imports = [rustArg] ++ imports;
  };

  pihole = bundle [
    (modulePath + /services/networking/pihole)
  ];

  realityProxy = bundle [
    (modulePath + /services/networking/reality-proxy)
  ];

  signedUpgrade = bundle [
    optionsSystem
    (modulePath + /services/signed-upgrade)
  ];

  stella = bundle [
    optionsSystem
    (modulePath + /services/stella)
  ];

  trafficShaping = bundle [
    (modulePath + /services/networking/traffic-shaping.nix)
  ];

  zapret = bundle [
    optionsDevice
    (modulePath + /services/networking/zapret)
  ];

  cloud = {
    imports = [
      (modulePath + /profiles/cloud.nix)
    ];
  };

  emulation = {
    imports = [
      (modulePath + /core/emulation.nix)
    ];
  };

  headless = {
    imports = [
      (modulePath + /profiles/headless.nix)
    ];
  };

  openssh = {
    imports = [
      (modulePath + /services/networking/openssh.nix)
    ];
  };

  secrets = {
    imports = [
      inputs.sops-nix.nixosModules.sops
      (modulePath + /services/secrets.nix)
    ];
  };

  turkTelekom = {
    imports = [
      zapret
      realityProxy
      (modulePath + /profiles/isp/turk-telekom.nix)
    ];
  };

  wireshark = {
    imports = [
      (modulePath + /services/networking/wireshark.nix)
    ];
  };

  default = {
    imports = [
      cloud
      emulation
      headless
      openssh
      pihole
      realityProxy
      secrets
      signedUpgrade
      stella
      trafficShaping
      turkTelekom
      wireshark
      zapret
    ];
  };
in {
  inherit
    cloud
    default
    emulation
    headless
    openssh
    pihole
    realityProxy
    secrets
    signedUpgrade
    stella
    trafficShaping
    turkTelekom
    wireshark
    zapret
    ;
}

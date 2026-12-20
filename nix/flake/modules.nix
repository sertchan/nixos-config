{rust}: let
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

  headless = {
    imports = [
      (modulePath + /profiles/headless.nix)
    ];
  };

  turkTelekom = {
    imports = [
      zapret
      realityProxy
      (modulePath + /profiles/isp/turk-telekom.nix)
    ];
  };

  default = {
    imports = [
      headless
      pihole
      realityProxy
      signedUpgrade
      stella
      trafficShaping
      turkTelekom
      zapret
    ];
  };
in {
  inherit
    default
    headless
    pihole
    realityProxy
    signedUpgrade
    stella
    trafficShaping
    turkTelekom
    zapret
    ;
}

{
  config,
  inputs ? {},
  lib,
  ...
}: let
  inherit (lib.attrsets) optionalAttrs;
  inherit (lib.modules) mkDefault mkIf mkMerge;

  sys = config.modules.system;
  mib = 1024 * 1024;
  gib = 1024 * mib;
  downloadBufferBytes = 64 * mib;
  collectBelow = 5 * gib;
  stopCollectingAt = 10 * gib;
  extraSubstituters = [
    "https://nix-community.cachix.org"
  ];
in {
  nix = {
    channel.enable = false;
    daemonCPUSchedPolicy = "batch";
    daemonIOSchedClass = "idle";
    extraOptions = "!include /etc/nix/access-tokens.conf";

    registry = optionalAttrs (inputs ? self) {
      nixos-config.flake = inputs.self;
    };

    settings = {
      use-xdg-base-directories = true;
      flake-registry = "/etc/nix/registry.json";
      warn-dirty = false;
      accept-flake-config = false;
      extra-experimental-features = [
        "auto-allocate-uids"
        "cgroups"
        "flakes"
        "nix-command"
      ];
      allowed-users = [
        "root"
        "@wheel"
      ];
      auto-allocate-uids = true;
      build-dir = "/nix/var/nix/builds";
      sandbox = true;
      use-cgroups = true;
      connect-timeout = 5;
      download-buffer-size = downloadBufferBytes;
      fallback = true;
      http-connections = 50;
      http3 = true;
      log-lines = 30;
      keep-going = true;
      keep-outputs = true;
      min-free = collectBelow;
      max-free = stopCollectingAt;
      extra-substituters = extraSubstituters;
      trusted-substituters = extraSubstituters;
      extra-trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };

    optimise = {
      automatic = true;
      dates = ["weekly"];
    };
  };

  systemd = mkMerge [
    {
      services.nix-daemon.serviceConfig = {
        Delegate = true;
        OOMScoreAdjust = mkDefault 350;
      };
    }
    (mkIf config.programs.nh.clean.enable {
      services.nh-clean.serviceConfig = {
        Nice = 19;
        CPUSchedulingPolicy = "idle";
        IOSchedulingClass = "idle";
      };

      timers.nh-clean.timerConfig.RandomizedDelaySec = "30min";
    })
    (mkIf (!config.nix.channel.enable) {
      tmpfiles.settings."10-nix-channels" = {
        "/root/.nix-defexpr/channels".R = {};
        "/nix/var/nix/profiles/per-user/root/channels*".R = {};
      };
    })
  ];

  programs.nh = {
    enable = true;
    flake = mkDefault "${config.users.users.${sys.mainUser}.home}/sertchan/nixos-config";
    clean = {
      enable = mkDefault true;
      dates = mkDefault "daily";
      extraArgs = mkDefault "--keep 5 --keep-since 3d";
    };
  };
}

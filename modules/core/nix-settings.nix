{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault;

  mib = 1024 * 1024;
  gib = 1024 * mib;
  downloadBufferBytes = 64 * mib;
  collectBelow = 5 * gib;
  stopCollectingAt = 10 * gib;
in {
  nix = {
    daemonCPUSchedPolicy = "batch";
    daemonIOSchedClass = "idle";

    settings = {
      use-xdg-base-directories = true;
      flake-registry = "/etc/nix/registry.json";
      warn-dirty = false;
      accept-flake-config = false;
      extra-experimental-features = [
        "flakes"
        "nix-command"
      ];
      allowed-users = [
        "root"
        "@wheel"
      ];
      sandbox = true;
      sandbox-fallback = false;
      extra-platforms = config.boot.binfmt.emulatedSystems;
      connect-timeout = 5;
      download-buffer-size = downloadBufferBytes;
      fallback = true;
      http-connections = 50;
      log-lines = 30;
      keep-going = true;
      min-free = toString collectBelow;
      max-free = toString stopCollectingAt;
      substituters = [
        "https://nix-community.cachix.org"
      ];
      trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };

    gc = {
      automatic = true;
      options = "--delete-older-than 3d";
      persistent = true;
      randomizedDelaySec = "30min";
      dates = "daily";
    };

    optimise = {
      automatic = true;
      dates = ["weekly"];
    };
  };

  nixpkgs.config.allowUnfree = true;

  systemd.services.nix-gc.serviceConfig = {
    Nice = 19;
    CPUSchedulingPolicy = "idle";
    IOSchedulingClass = "idle";
  };

  programs.nh = {
    enable = true;
    flake = mkDefault "${config.users.users.seyhan.home}/sertchan/nixos-config";
  };
}

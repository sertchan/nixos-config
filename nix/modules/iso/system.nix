{
  lib,
  pkgs,
  ...
}: let
  inherit (lib.modules) mkForce;
  inherit (lib.trivial) release;
in {
  documentation = {
    enable = mkForce false;
    dev.enable = mkForce false;
    doc.enable = mkForce false;
    info.enable = mkForce false;
    man = {
      enable = mkForce false;
      man-db.enable = mkForce false;
    };
    nixos.enable = mkForce false;
  };

  environment.defaultPackages = mkForce [];

  networking.hostName = "nixos-installer";

  nixpkgs.overlays = mkForce [];

  programs = {
    git = {
      enable = true;
      package = pkgs.gitMinimal;
    };
    less.enable = mkForce false;
    nano.enable = mkForce false;
  };

  security.pam.loginLimits = [
    {
      domain = "*";
      item = "nofile";
      type = "soft";
      value = "65536";
    }
    {
      domain = "*";
      item = "nofile";
      type = "hard";
      value = "65536";
    }
  ];

  services.userborn.enable = true;

  system = {
    disableInstallerTools = true;
    etc.overlay = {
      enable = true;
      mutable = false;
    };
    extraDependencies = mkForce [];
    installer.channel.enable = false;
    stateVersion = release;
    switch.enable = false;
    tools = {
      nixos-enter.enable = true;
      nixos-install.enable = true;
      nixos-rebuild.enable = true;
    };
  };
}

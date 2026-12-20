{
  inputs ? {},
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault mkForce mkIf;
in {
  documentation = {
    nixos.enable = false;
    doc.enable = false;
    info.enable = false;
  };

  environment = {
    defaultPackages = mkForce [];
    variables = {
      DO_NOT_TRACK = "1";
      NIXPKGS_CONFIG = mkForce "";
      SYSTEMD_PAGERSECURE = "true";
    };
  };

  programs = {
    command-not-found.enable = mkDefault false;
    nano.enable = mkDefault false;
    nix-ld.enable = mkDefault true;
  };

  services = {
    journald.settings.Journal.SystemMaxUse = "500M";
    lvm.enable = mkDefault false;
    smartd.enable = mkDefault true;
    speechd.enable = false;
    userborn.enable = mkDefault true;
  };

  system = {
    configurationRevision = mkIf (inputs ? self) (mkDefault (inputs.self.shortRev or inputs.self.dirtyShortRev or "dirty"));
    disableInstallerTools = mkDefault true;
    tools = {
      nixos-option.enable = mkDefault true;
      nixos-version.enable = mkDefault true;
    };
  };

  systemd = {
    enableStrictShellChecks = true;
    oomd = {
      enable = mkDefault true;
      enableRootSlice = mkDefault true;
      enableSystemSlice = mkDefault true;
      enableUserSlices = mkDefault true;
      settings.OOM.DefaultMemoryPressureDurationSec = mkDefault "20s";
    };
  };
}

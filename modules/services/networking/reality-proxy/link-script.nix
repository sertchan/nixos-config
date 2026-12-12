{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (builtins) readFile;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config;};

  printLink = pkgs.writeShellApplication {
    name = "reality-link";
    runtimeInputs = with pkgs; [coreutils qrencode];
    text =
      ''
        dir=${shared.secretDir}
        endpoint=${cfg.endpoint}
        port=${toString cfg.port}
        camouflage=${cfg.camouflage}
        fingerprint=safari
      ''
      + readFile ./reality-link.sh;
  };
in
  mkIf cfg.enable {
    environment.systemPackages = [printLink];
  }

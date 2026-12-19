{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (builtins) readFile;
  inherit (lib.attrsets) mapAttrs;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  profiles = (pkgs.formats.json {}).generate "reality-clients.json" (mapAttrs (_: user:
      shared.mkClientProfile {
        inherit (user) camouflage fingerprint;
      })
    cfg.users);

  respond = pkgs.writeShellApplication {
    name = "reality-profile-response";
    runtimeInputs = [pkgs.coreutils];
    text = readFile ./profile-response.sh;
  };

  printLink = pkgs.writeShellApplication {
    name = "reality-link";
    runtimeInputs = with pkgs; [coreutils gawk gnused iproute2 jq nftables qrencode socat];
    text =
      ''
        dir=${shared.secretDir}
        profiles=${profiles}
        fill=${pkgs.writeText "reality-fill.jq" shared.fillProfile}
        respond=${getExe respond}
      ''
      + readFile ./reality-link.sh;
  };
in
  mkIf cfg.enable {
    environment.systemPackages = [printLink];
  }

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
        inherit (user) sni fingerprint;
      })
    cfg.users);

  serve =
    pkgs.runCommandLocal "reality-profile-serve" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "reality-profile-serve";
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/reality-profile-serve" ${./serve.rs}
    '';

  printLink = pkgs.writeShellApplication {
    name = "reality-link";
    runtimeInputs = with pkgs; [coreutils gawk gnused iproute2 jq nftables qrencode];
    text =
      ''
        dir=${shared.secretDir}
        profiles=${profiles}
        fill=${pkgs.writeText "reality-fill.jq" shared.fillProfile}
        serve=${getExe serve}
      ''
      + readFile ./reality-link.sh;
  };
in
  mkIf cfg.enable {
    environment.systemPackages = [printLink];
  }

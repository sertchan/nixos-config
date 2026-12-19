{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.attrsets) mapAttrs;
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  profiles = (pkgs.formats.json {}).generate "reality-clients.json" (mapAttrs (_: user:
      shared.mkClientProfile {
        inherit (user) sni fingerprint;
      })
    cfg.users);

  fill = pkgs.writeText "reality-fill.jq" shared.fillProfile;

  printLink =
    pkgs.runCommandLocal "reality-link" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "reality-link";

      IP_BIN = getExe' pkgs.iproute2 "ip";
      JQ_BIN = getExe pkgs.jq;
      NFT_BIN = getExe pkgs.nftables;
      QRENCODE_BIN = getExe pkgs.qrencode;
      REALITY_SECRET_DIR = shared.secretDir;
      REALITY_PROFILES = "${profiles}";
      REALITY_FILL_JQ = "${fill}";
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/reality-link" ${./reality-link.rs}
    '';
in
  mkIf cfg.enable {
    environment.systemPackages = [printLink];
  }

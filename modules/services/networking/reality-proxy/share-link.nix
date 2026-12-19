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

  printLink =
    pkgs.runCommandLocal "reality-link" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "reality-link";

      IP_BIN = getExe' pkgs.iproute2 "ip";
      NFT_BIN = getExe pkgs.nftables;
      QRENCODE_BIN = getExe pkgs.qrencode;
      REALITY_SECRET_DIR = shared.secretDir;
      REALITY_PROFILES = "${profiles}";
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 --check-cfg 'cfg(harness)' --check-cfg 'cfg(test)' -o "$out/bin/reality-link" ${./reality-link.rs}
    '';
in
  mkIf cfg.enable {
    environment.systemPackages = [printLink];
  }

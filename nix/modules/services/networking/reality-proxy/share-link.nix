{
  config,
  lib,
  pkgs,
  rust,
  ...
}: let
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

  printLink = rust.mkRustTool {
    inherit pkgs;
    name = "reality-link";
    src = "networking/reality-proxy/reality-link.rs";
    useJson = true;
    env = {
      NFT_BIN = getExe pkgs.nftables;
      QRENCODE_BIN = getExe pkgs.qrencode;
      REALITY_SECRET_DIR = shared.secretDir;
      REALITY_PROFILES = "${profiles}";
    };
  };
in
  mkIf cfg.enable {
    environment.systemPackages = [printLink];
  }

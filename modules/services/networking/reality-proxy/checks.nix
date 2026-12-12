{
  config,
  lib,
  pkgs,
  utils,
  ...
}: let
  inherit (lib.modules) mkIf;
  inherit (lib.strings) concatStringsSep;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config;};

  testSecrets = "secrets";
  testClients =
    if cfg.users == []
    then ["probe"]
    else cfg.users;
  testSettings = shared.mkSettings {
    secrets = testSecrets;
    users = testClients;
  };

  configCheck = pkgs.runCommand "reality-proxy-config-test" {nativeBuildInputs = with pkgs; [bash gnused sing-box];} ''
    mkdir -p ${testSecrets}/users
    pair=$(sing-box generate reality-keypair)
    printf '%s\n' "$pair" | sed -n 's/^PrivateKey: //p' >${testSecrets}/private_key
    sing-box generate rand --hex 8 >${testSecrets}/short_id
    for name in ${concatStringsSep " " testClients}; do
      sing-box generate uuid >${testSecrets}/users/$name
    done
    bash -euo pipefail <<'SCRIPT'
    ${utils.genJqSecretsReplacementSnippet testSettings "config.json"}
    SCRIPT
    sing-box check -c config.json
    touch "$out"
  '';
in
  mkIf cfg.enable {
    system = {
      build.realityProxyConfigTest = configCheck;
      checks = [configCheck];
    };
  }

{
  config,
  lib,
  pkgs,
  utils,
  ...
}: let
  inherit (lib.modules) mkIf;
  inherit (builtins) head;
  inherit (lib.strings) concatStringsSep;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  testSecrets = "secrets";
  testClients =
    if cfg.users == []
    then ["probe"]
    else cfg.users;
  testSettings = shared.mkSettings {
    secrets = testSecrets;
    users = testClients;
  };

  clientTemplate = (pkgs.formats.json {}).generate "reality-client-test.json" (shared.mkClientProfile {
    uuid = "@UUID@";
    publicKey = "@PUBLIC_KEY@";
    shortId = "@SHORT_ID@";
  });

  configCheck = pkgs.runCommand "reality-proxy-config-test" {nativeBuildInputs = with pkgs; [bash gnused sing-box];} ''
    mkdir -p ${testSecrets}/users
    pair=$(sing-box generate reality-keypair)
    printf '%s\n' "$pair" | sed -n 's/^PrivateKey: //p' >${testSecrets}/private_key
    public_key=$(printf '%s\n' "$pair" | sed -n 's/^PublicKey: //p')
    sing-box generate rand --hex 8 >${testSecrets}/short_id
    for name in ${concatStringsSep " " testClients}; do
      sing-box generate uuid >${testSecrets}/users/$name
    done
    bash -euo pipefail <<'SCRIPT'
    ${utils.genJqSecretsReplacementSnippet testSettings "server.json"}
    SCRIPT
    sing-box check -c server.json

    sed -e "s|@UUID@|$(cat ${testSecrets}/users/${head testClients})|" \
      -e "s|@PUBLIC_KEY@|$public_key|" \
      -e "s|@SHORT_ID@|$(cat ${testSecrets}/short_id)|" \
      ${clientTemplate} >client.json
    sing-box check -c client.json
    touch "$out"
  '';
in
  mkIf cfg.enable {
    system = {
      build.realityProxyConfigTest = configCheck;
      checks = [configCheck];
    };
  }

{
  config,
  lib,
  pkgs,
  utils,
  ...
}: let
  inherit (builtins) attrNames;
  inherit (lib.attrsets) mapAttrs;
  inherit (lib.modules) mkIf;
  inherit (lib.strings) escapeShellArgs;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  json = pkgs.formats.json {};
  fill = pkgs.writeText "reality-fill.jq" shared.fillProfile;

  testSecrets = "secrets";
  testClients =
    if cfg.users == {}
    then {
      probe = {
        camouflage = cfg.probeCamouflage;
        fingerprint = "safari";
      };
    }
    else cfg.users;
  testSettings = shared.mkSettings {
    secrets = testSecrets;
    users = testClients;
  };

  profiles = json.generate "reality-clients-test.json" (mapAttrs (_: user:
      shared.mkClientProfile {
        inherit (user) camouflage fingerprint;
      })
    testClients);

  configCheck = pkgs.runCommand "reality-proxy-config-test" {nativeBuildInputs = with pkgs; [bash coreutils gnused jq sing-box];} ''
    mkdir -p ${testSecrets}/users
    pair=$(sing-box generate reality-keypair)
    printf '%s\n' "$pair" | sed -n 's/^PrivateKey: //p' >${testSecrets}/private_key
    public_key=$(printf '%s\n' "$pair" | sed -n 's/^PublicKey: //p')
    sing-box generate rand --hex 8 >${testSecrets}/short_id
    clients=(${escapeShellArgs (attrNames testClients)})
    for name in "''${clients[@]}"; do
      sing-box generate uuid >"${testSecrets}/users/$name"
    done
    bash -euo pipefail <<'SCRIPT'
    ${utils.genJqSecretsReplacementSnippet testSettings "server.json"}
    SCRIPT
    sing-box check -c server.json

    for name in "''${clients[@]}"; do
      jq --arg name "$name" --arg uuid "$(cat "${testSecrets}/users/$name")" \
        --arg public_key "$public_key" --arg short_id "$(cat ${testSecrets}/short_id)" \
        -f ${fill} ${profiles} >client.json
      sing-box check -c client.json
    done
    touch "$out"
  '';
in
  mkIf cfg.enable {
    system = {
      build.realityProxyConfigTest = configCheck;
      checks = [configCheck];
    };
  }

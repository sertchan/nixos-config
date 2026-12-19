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
        allowT3Code = false;
        sni = cfg.defaultSni;
        fingerprint = "safari";
      };
    }
    else cfg.users;
  testSettings = shared.mkSettings {
    secrets = testSecrets;
    users = testClients;
  };

  closedSettings = shared.mkSettings {
    secrets = testSecrets;
    users = mapAttrs (_: user: user // {allowT3Code = false;}) testClients;
  };
  closedRules = json.generate "reality-closed-rules.json" closedSettings.route.rules;
  clientPermissions = json.generate "reality-client-permissions.json" (mapAttrs (_: user: {inherit (user) allowT3Code;}) testClients);

  profiles = json.generate "reality-clients-test.json" (mapAttrs (_: user:
      shared.mkClientProfile {
        inherit (user) sni fingerprint;
      })
    testClients);

  configCheck = pkgs.runCommand "reality-proxy-config-test" {nativeBuildInputs = with pkgs; [bash coreutils gnused jq sing-box];} ''
    mkdir -p ${testSecrets}/users
    pair=$(sing-box generate reality-keypair)
    printf '%s\n' "$pair" | sed -n 's/^PrivateKey: //p' >${testSecrets}/private_key
    printf '%s\n' "$pair" | sed -n 's/^PublicKey: //p' >${testSecrets}/public_key
    sing-box generate rand --hex 8 >${testSecrets}/short_id
    clients=(${escapeShellArgs (attrNames testClients)})
    for name in "''${clients[@]}"; do
      sing-box generate uuid >"${testSecrets}/users/$name"
    done
    bash -euo pipefail <<'SCRIPT'
    ${utils.genJqSecretsReplacementSnippet testSettings "server.json"}
    SCRIPT
    sing-box check -c server.json
    jq -e --slurpfile clients ${clientPermissions} --slurpfile closed ${closedRules} '
      3773 as $port |
      ($clients[0] | to_entries | map(select(.value.allowT3Code) | .key)) as $allowed |
      .route.rules as $rules |
      ($rules | map(select(.override_port == $port))) as $routes |
      $rules[-1] == {ip_is_private: true, action: "reject"} and
      ($rules - $routes) == $closed[0] and
      $routes == (if $allowed == [] then [] else [{
        auth_user: $allowed,
        network: "tcp",
        ip_cidr: ["10.53.0.81/32"],
        port: [$port],
        action: "route",
        outbound: "direct",
        override_address: "127.0.0.1",
        override_port: $port
      }] end)
    ' server.json >/dev/null

    for name in "''${clients[@]}"; do
      jq --arg name "$name" --rawfile uuid "${testSecrets}/users/$name" \
        --rawfile public_key "${testSecrets}/public_key" --rawfile short_id "${testSecrets}/short_id" \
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

{
  config,
  lib,
  pkgs,
  utils,
  ...
}: let
  inherit (builtins) attrNames;
  inherit (lib.attrsets) mapAttrs;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (lib.strings) escapeShellArgs;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  json = pkgs.formats.json {};
  renderBin =
    pkgs.runCommandLocal "reality-link-render" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "reality-link-render";
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 --cfg harness --check-cfg 'cfg(harness)' --check-cfg 'cfg(test)' -o "$out/bin/reality-link-render" ${./reality-link.rs}
    '';

  testSecrets = "secrets";
  testClients =
    if cfg.users == {}
    then {
      probe = {
        allowedForwards = [];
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
    users = mapAttrs (_: user: user // {allowedForwards = [];}) testClients;
  };
  closedRules = json.generate "reality-closed-rules.json" closedSettings.route.rules;
  forwardSpec = json.generate "reality-forwards.json" (mapAttrs (_: fwd: {
      inherit (fwd) address tunnelPort targetPort restricted;
    })
    cfg.localForwards);
  clientPermissions = json.generate "reality-client-permissions.json" (mapAttrs (_: user: {inherit (user) allowedForwards;}) testClients);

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
    jq -e --slurpfile forwards ${forwardSpec} --slurpfile clients ${clientPermissions} --slurpfile closed ${closedRules} '
      .route.rules as $rules |
      ($forwards[0] | to_entries | map(select(.value.restricted))) as $restricted |
      ($restricted | map(
        .key as $name |
        .value as $fwd |
        ($clients[0] | to_entries | map(select(.value.allowedForwards | index($name) != null) | .key)) as $allowed |
        if $allowed == [] then empty else {
          auth_user: $allowed,
          network: "tcp",
          ip_cidr: ["\($fwd.address)/32"],
          port: [$fwd.tunnelPort],
          action: "route",
          outbound: "direct",
          override_address: "127.0.0.1",
          override_port: $fwd.targetPort
        } end
      )) as $expectedRestricted |
      ($rules | map(select(has("auth_user") and .action == "route"))) as $actualRestricted |
      $rules[-1] == {ip_is_private: true, action: "reject"} and
      $actualRestricted == $expectedRestricted and
      ($rules - $actualRestricted) == $closed[0]
    ' server.json >/dev/null

    for name in "''${clients[@]}"; do
      ${getExe renderBin} render ${profiles} "$name" \
        "${testSecrets}/users/$name" "${testSecrets}/public_key" "${testSecrets}/short_id" >client.json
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

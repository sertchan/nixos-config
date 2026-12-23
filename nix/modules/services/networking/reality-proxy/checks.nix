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

  json = pkgs.formats.json {};
  renderBin = rust.mkRustTool {
    inherit pkgs;
    name = "reality-link-render";
    src = "networking/reality-proxy/reality-link.rs";
    useJson = true;
    extraFlags = ["--cfg" "harness"];
  };
  harnessBin = rust.mkRustTool {
    inherit pkgs;
    name = "reality-proxy-harness";
    src = "networking/reality-proxy/harness.rs";
    useJson = true;
    env = {
      SING_BOX_BIN = getExe pkgs.sing-box;
      RENDER_BIN = getExe renderBin;
    };
  };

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
  settingsFile = json.generate "reality-server-settings.json" testSettings;

  closedSettings = shared.mkSettings {
    secrets = testSecrets;
    users = mapAttrs (_: user: user // {allowedForwards = [];}) testClients;
  };
  closedRules = json.generate "reality-closed-rules.json" closedSettings.route.rules;
  forwardSpec = json.generate "reality-forwards.json" (mapAttrs (_: fwd: {
      inherit (fwd) address hostnames proxyPort tunnelPort targetAddress targetPort restricted;
    })
    cfg.localForwards);
  clientPermissions = json.generate "reality-client-permissions.json" (mapAttrs (_: user: {inherit (user) allowedForwards;}) testClients);

  profiles = json.generate "reality-clients-test.json" (mapAttrs (_: user:
      shared.mkClientProfile {
        inherit (user) sni fingerprint;
      })
    testClients);

  configCheck = pkgs.runCommand "reality-proxy-config-test" {} ''
    ${getExe harnessBin} ${settingsFile} ${forwardSpec} ${clientPermissions} ${closedRules} ${profiles}
    touch "$out"
  '';
in
  mkIf cfg.enable {
    system = {
      build.realityProxyConfigTest = configCheck;
      checks = [configCheck];
    };
  }

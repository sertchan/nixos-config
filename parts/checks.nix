{
  inputs,
  pkgs,
}: let
  inherit (builtins) concatLists elem filter;
  inherit (pkgs.lib.attrsets) mapAttrsToList mergeAttrsList optionalAttrs;
  inherit (pkgs.lib.lists) optionals;
  inherit (pkgs.lib.strings) concatLines;

  inherit (inputs) self;

  mkCheck = name: nativeBuildInputs: script:
    pkgs.runCommand "check-${name}" {inherit nativeBuildInputs;} ''
      ${script}
      touch $out
    '';

  mkRustTest = name: src:
    mkCheck name [pkgs.gcc pkgs.rustc] ''
      rustc --test -D warnings --edition 2021 --check-cfg 'cfg(harness)' --check-cfg 'cfg(test)' -o ${name}-test ${src}
      ./${name}-test
    '';

  hostWarnings = name: nixos: let
    cfg = nixos.config;
    hmUsers = (cfg.home-manager or {}).users or {};
  in
    map (w: "${name}: ${w}") cfg.warnings
    ++ concatLists (mapAttrsToList (user: u: map (w: "${name}/${user}: ${w}") u.warnings) hmUsers);

  allWarnings = concatLists (mapAttrsToList hostWarnings self.nixosConfigurations);

  hostChecks = name: nixos: let
    cfg = nixos.config;
    services = cfg.modules.services or {};
    mainUser = cfg.modules.system.mainUser or null;
    hmUser =
      if mainUser != null
      then ((cfg.home-manager or {}).users or {}).${mainUser} or null
      else null;
    niriConfig =
      if hmUser != null
      then (hmUser.xdg.configFile.niri or {}).source or null
      else null;
  in
    optionalAttrs ((cfg.programs.niri.enable or false) && niriConfig != null) {
      "niri-config-${name}" = mkCheck "niri-config-${name}" [cfg.programs.niri.package] "niri validate -c ${niriConfig}/config.kdl";
    }
    // optionalAttrs ((services.zapret.enable or false) && cfg.system.build ? zapretStrategyTest) {
      "zapret-strategy-${name}" = cfg.system.build.zapretStrategyTest;
    }
    // optionalAttrs ((services.realityProxy.enable or false) && cfg.system.build ? realityProxyConfigTest) {
      "reality-proxy-${name}" = cfg.system.build.realityProxyConfigTest;
    }
    // optionalAttrs ((services.signedUpgrade.enable or false) && cfg.system.build ? signedUpgradeTest) {
      "signed-upgrade-${name}" = cfg.system.build.signedUpgradeTest;
    };

  standaloneVps = inputs.nixpkgs.lib.nixosSystem {
    specialArgs = {inherit inputs;};
    modules = [
      (self + "/modules/options/device.nix")
      (self + "/modules/options/system.nix")
      (self + "/modules/options/style.nix")
      (self + "/modules/core")
      (self + "/modules/services/networking/zapret")
      (self + "/modules/services/networking/reality-proxy")
      (self + "/modules/profiles/turk-telekom.nix")
      {
        nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
        fileSystems."/" = {
          device = "/dev/vda1";
          fsType = "ext4";
        };
        system.stateVersion = inputs.nixpkgs.lib.trivial.release;
        networking.networkmanager.enable = false;
        modules = {
          system.mainUser = "admin";
          services.realityProxy = {
            enable = true;
            endpoint = "vps.example.com";
            users.client = {};
          };
        };
      }
    ];
  };

  vpsConfig = standaloneVps.config;
  vpsErrors =
    (map (a: a.message) (filter (a: !a.assertion) vpsConfig.assertions))
    ++ vpsConfig.warnings
    ++ optionals (vpsConfig.modules.services.realityProxy.addressStrategy != "prefer_ipv6") [
      "expected standalone VPS addressStrategy to be prefer_ipv6"
    ]
    ++ optionals vpsConfig.modules.services.zapret.enable [
      "expected standalone VPS to keep zapret disabled"
    ]
    ++ optionals (vpsConfig.modules.device.wirelessInterface != null) [
      "expected standalone VPS wirelessInterface to default to null"
    ]
    ++ optionals (!(vpsConfig.users.users ? admin) || vpsConfig.users.users ? seyhan) [
      "expected standalone VPS to create only the configured mainUser"
    ]
    ++ optionals (elem "networkmanager" vpsConfig.users.users.admin.extraGroups) [
      "expected headless VPS user to omit networkmanager group when NetworkManager is disabled"
    ];
in
  {
    formatting = mkCheck "formatting" [pkgs.alejandra] "alejandra --check ${self}";
    lua-formatting = mkCheck "lua-formatting" [pkgs.stylua] "stylua --check ${self}";
    rust-formatting = mkCheck "rust-formatting" [pkgs.findutils pkgs.rustfmt] ''
      find ${self} -name '*.rs' -exec rustfmt --edition 2021 --check {} +
    '';
    shellcheck = mkCheck "shellcheck" [pkgs.findutils pkgs.shellcheck] ''
      find ${self} -name '*.sh' -exec shellcheck -s bash -e SC2154 {} +
    '';
    stella-rapl = mkRustTest "stella-rapl" "${self}/modules/services/stella/rapl.rs";
    stella-perf = mkRustTest "stella-perf" "${self}/modules/services/stella/perf.rs";
    stella-turbostat = mkRustTest "stella-turbostat" "${self}/modules/services/stella/turbostat.rs";
    pihole-gravity = mkRustTest "pihole-gravity" "${self}/modules/services/networking/pihole/gravity.rs";
    pihole-lists = mkRustTest "pihole-lists" "${self}/modules/services/networking/pihole/lists.rs";
    reality-keys = mkRustTest "reality-keys" "${self}/modules/services/networking/reality-proxy/keys.rs";
    reality-link = mkRustTest "reality-link" "${self}/modules/services/networking/reality-proxy/reality-link.rs";
    signed-upgrade-unit = mkRustTest "signed-upgrade-unit" "${self}/modules/services/signed-upgrade/upgrade.rs";
    unbound-cache = mkRustTest "unbound-cache" "${self}/modules/services/networking/pihole/cache.rs";
    traffic-shaping = mkRustTest "traffic-shaping" "${self}/modules/services/networking/traffic-shaping.rs";
    zapret-cleanup = mkRustTest "zapret-cleanup" "${self}/modules/services/networking/zapret/cleanup.rs";
    zapret-network-select = mkRustTest "zapret-network-select" "${self}/modules/services/networking/zapret/network-select.rs";
    zapret-network-dispatcher = mkRustTest "zapret-network-dispatcher" "${self}/modules/services/networking/zapret/network-dispatcher.rs";
    lint = mkCheck "lint" [pkgs.statix] "statix check ${self}";
    dead-code = mkCheck "dead-code" [pkgs.deadnix] "deadnix --fail ${self}";
    no-comments = mkCheck "no-comments" [pkgs.gnugrep] ''
      fail=0
      check_pattern() {
        pattern=$1
        shift
        if grep -rn -E "$pattern" "$@" ${self}; then
          fail=1
        fi
      }
      check_pattern '^[[:space:]]*#' --include='*.nix'
      if grep -rn -E '^[[:space:]]*#' --include='*.sh' ${self} | grep -v ':1:#!'; then
        fail=1
      fi
      check_pattern '^[[:space:]]*--' --include='*.lua'
      check_pattern '^[[:space:]]*(//|/\*)' --include='*.kdl' --include='*.rs' --include='*.c' --include='*.mjs'
      check_pattern '/\*' --include='*.css'
      [ "$fail" -eq 0 ]
    '';
    warnings = mkCheck "warnings" [] ''
      warnings=${pkgs.writeText "eval-warnings" (concatLines allWarnings)}
      if [ -s "$warnings" ]; then
        cat "$warnings" >&2
        exit 1
      fi
    '';
    standalone-proxy-host = mkCheck "standalone-proxy-host" [] ''
      errors=${pkgs.writeText "standalone-vps-errors" (concatLines vpsErrors)}
      if [ -s "$errors" ]; then
        cat "$errors" >&2
        exit 1
      fi
    '';
    t3code-usage = mkCheck "t3code-usage" [pkgs.nodejs_26] "node --test ${self}/homes/seyhan/programs/t3code/usage.test.mjs";
  }
  // mergeAttrsList (mapAttrsToList hostChecks self.nixosConfigurations)

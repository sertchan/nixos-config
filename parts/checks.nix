{
  inputs,
  pkgs,
}: let
  inherit (builtins) concatLists elem filter;
  inherit (pkgs.lib.attrsets) mapAttrsToList;
  inherit (pkgs.lib.lists) optionals;
  inherit (pkgs.lib.strings) concatLines;

  inherit (inputs) self;
  host = self.nixosConfigurations.arda-nirvana.config;
  niriConfig = host.home-manager.users.${host.modules.system.mainUser}.xdg.configFile.niri.source;

  hostWarnings = name: nixos: let
    cfg = nixos.config;
    hmUsers = (cfg.home-manager or {}).users or {};
  in
    map (w: "${name}: ${w}") cfg.warnings
    ++ concatLists (mapAttrsToList (user: u: map (w: "${name}/${user}: ${w}") u.warnings) hmUsers);

  allWarnings = concatLists (mapAttrsToList hostWarnings self.nixosConfigurations);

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
        system.stateVersion = host.system.stateVersion;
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

  mkCheck = name: nativeBuildInputs: script:
    pkgs.runCommand "check-${name}" {inherit nativeBuildInputs;} ''
      ${script}
      touch $out
    '';
in {
  formatting = mkCheck "formatting" [pkgs.alejandra] "alejandra --check ${self}";
  lua-formatting = mkCheck "lua-formatting" [pkgs.stylua] "stylua --check ${self}";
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
  niri-config = mkCheck "niri-config" [host.programs.niri.package] "niri validate -c ${niriConfig}/config.kdl";
  t3code-usage = mkCheck "t3code-usage" [pkgs.nodejs_26] "node --test ${self}/homes/seyhan/programs/t3code/usage.test.mjs";
  zapret-strategy = host.system.build.zapretStrategyTest;
  reality-proxy = host.system.build.realityProxyConfigTest;
  signed-upgrade = host.system.build.signedUpgradeTest;
}

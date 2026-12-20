{
  inputs,
  pkgs,
  rust,
}: let
  inherit (builtins) attrNames attrValues concatLists elem filter isAttrs isInt isList length toJSON;
  inherit (pkgs.lib.attrsets) filterAttrs mapAttrs mapAttrsToList mergeAttrsList optionalAttrs;
  inherit (pkgs.lib.debug) runTests;
  inherit (pkgs.lib.lists) groupBy optionals;
  inherit (pkgs.lib.meta) getExe;
  inherit (pkgs.lib.strings) concatLines concatStringsSep escapeShellArg hasSuffix;
  inherit (pkgs.lib.trivial) importTOML;

  inherit (inputs) self;

  lintBin = (import ./hooks.nix {inherit pkgs rust;}).lint;
  jsonLib = rust.mkJsonLib pkgs;
  json = pkgs.formats.json {};

  mkCheck = name: nativeBuildInputs: script:
    pkgs.runCommandLocal "check-${name}" {
      inherit nativeBuildInputs;
      __structuredAttrs = true;
      strictDeps = true;
    } ''
      ${script}
      touch "$out"
    '';

  mkRustTest = name: src:
    rust.mkRustTest {
      inherit pkgs name src;
    };

  mkJsonRustTest = name: src:
    rust.mkRustTest {
      inherit pkgs name src;
      useJson = true;
    };

  jsonBinSources = [
    "networking/pihole/lists.rs"
    "networking/reality-proxy/harness.rs"
    "networking/reality-proxy/reality-link.rs"
    "repo/eval-stats.rs"
    rust.lintSrc
    "stella/nvme.rs"
  ];

  plainBinSources = [
    "desktop/wallpapers.rs"
    "desktop/wofi-toggle.rs"
    "networking/pihole/cache.rs"
    "networking/pihole/gravity.rs"
    "networking/reality-proxy/keys.rs"
    "networking/traffic-shaping.rs"
    "networking/zapret/cleanup.rs"
    "networking/zapret/network-dispatcher.rs"
    "networking/zapret/network-select.rs"
    "repo/commit-msg.rs"
    "repo/fmt.rs"
    "repo/pre-commit.rs"
    "repo/pre-push.rs"
    "repo/task.rs"
    "signed-upgrade/harness.rs"
    "signed-upgrade/upgrade.rs"
    "stella/perf.rs"
    "stella/rapl.rs"
    "stella/turbostat.rs"
  ];

  clippyManifest = json.generate "rust-clippy-manifest.json" {
    inherit (rust) edition cfgFlags clippyFlags;
    jsonLib = "${jsonLib}/lib/libnixos_json.rlib";
    libSrc = "lib/json.rs";
    jsonBins = jsonBinSources;
    plainBins = plainBinSources;
    modules = rust.moduleSources;
    harnessJsonBins = ["networking/reality-proxy/reality-link.rs"];
    harnessPlainBins = ["signed-upgrade/upgrade.rs"];
  };

  hostWarnings = name: nixos: let
    cfg = nixos.config;
    hmUsers = (cfg.home-manager or {}).users or {};
  in
    map (w: "${name}: ${w}") cfg.warnings
    ++ concatLists (mapAttrsToList (user: u: map (w: "${name}/${user}: ${w}") u.warnings) hmUsers);

  allWarnings = concatLists (mapAttrsToList hostWarnings self.nixosConfigurations);

  isLiveOption = opt: (opt ? _type) && opt._type == "option" && (opt.visible or true) != false;
  isLiveService = opt: !(opt ? _type) && (opt ? enable);
  isPortName = name: name == "port" || hasSuffix "Port" name;

  servicePorts = serviceOpts: service: cfg: let
    optSet = serviceOpts.${service};
    portOptNames = filter (name: isPortName name && isLiveOption optSet.${name}) (builtins.attrNames optSet);
    directPorts = concatLists (
      map (
        option: let
          value = cfg.${option};
        in
          optionals (isInt value) [
            {
              port = toString value;
              owner = "${service}.${option}";
            }
          ]
      )
      portOptNames
    );
    websitePort =
      optionals (
        (optSet ? website)
        && !(optSet.website ? _type)
        && (optSet.website ? port)
        && isLiveOption optSet.website.port
        && isInt cfg.website.port
      ) [
        {
          port = toString cfg.website.port;
          owner = "${service}.website.port";
        }
      ];
  in
    directPorts ++ websitePort;

  hostPortCollisions = host: nixos: let
    serviceOpts = filterAttrs (_: isLiveService) ((nixos.options.modules or {}).services or {});
    services = nixos.config.modules.services or {};
    ports = concatLists (map (service: servicePorts serviceOpts service services.${service}) (builtins.attrNames serviceOpts));
    grouped = groupBy (entry: entry.port) ports;
    collisions = filter (owners: length owners > 1) (attrValues (mapAttrs (_: map (entry: entry.owner)) grouped));
  in
    map (owners: "${host}: port collision between ${concatStringsSep " and " owners}") collisions;

  portErrors = concatLists (mapAttrsToList hostPortCollisions self.nixosConfigurations);

  sameArchHosts = filterAttrs (_: nixos: nixos.pkgs.stdenv.hostPlatform.system == pkgs.stdenv.hostPlatform.system) self.nixosConfigurations;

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
    specialArgs = {inherit inputs rust;};
    modules = [
      inputs.sops-nix.nixosModules.sops
      (self + "/nix/modules/options/device.nix")
      (self + "/nix/modules/options/fleet.nix")
      (self + "/nix/modules/options/system.nix")
      (self + "/nix/modules/options/style.nix")
      (self + "/nix/modules/core")
      (self + "/nix/modules/services/networking/openssh.nix")
      (self + "/nix/modules/services/networking/zapret")
      (self + "/nix/modules/services/networking/reality-proxy")
      (self + "/nix/modules/services/secrets.nix")
      (self + "/nix/modules/profiles/cloud.nix")
      (self + "/nix/modules/profiles/headless.nix")
      (self + "/nix/modules/profiles/isp/turk-telekom.nix")
      {
        nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
        fileSystems."/" = {
          device = "/dev/vda1";
          fsType = "ext4";
        };
        system.stateVersion = inputs.nixpkgs.lib.trivial.release;
        networking.networkmanager.enable = false;
        modules = {
          profiles = {
            cloud.enable = true;
            headless.enable = true;
          };
          system = {
            emulation.enable = true;
            mainUser = "admin";
            users = ["admin" "viewer"];
          };
          services = {
            openssh = {
              enable = true;
              fail2ban.webJails.app = {
                unit = "app";
                regexes = [
                  "^fail1 <HOST>$"
                  "^fail2 <HOST>$"
                ];
              };
            };
            realityProxy = {
              enable = true;
              endpoint = "vps.example.com";
              users.client = {};
            };
            secrets.enable = true;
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
    ++ optionals (!(vpsConfig.users.users ? admin) || !(vpsConfig.users.users ? viewer) || vpsConfig.users.users ? seyhan) [
      "expected standalone VPS to create only the configured users"
    ]
    ++ optionals (elem "wheel" vpsConfig.users.users.viewer.extraGroups) [
      "expected non-main user viewer to omit wheel group"
    ]
    ++ optionals (elem "networkmanager" vpsConfig.users.users.admin.extraGroups) [
      "expected headless VPS user to omit networkmanager group when NetworkManager is disabled"
    ]
    ++ optionals vpsConfig.systemd.enableEmergencyMode [
      "expected headless profile to disable systemd emergency mode"
    ]
    ++ optionals (vpsConfig.nixpkgs.config.allowUnfree or false) [
      "expected headless VPS to keep nixpkgs.config.allowUnfree disabled"
    ]
    ++ optionals vpsConfig.hardware.enableRedistributableFirmware [
      "expected cloud profile to disable redistributable firmware"
    ]
    ++ optionals (!vpsConfig.services.openssh.startWhenNeeded) [
      "expected hardened openssh to enable socket activation"
    ]
    ++ optionals (!vpsConfig.services.fail2ban.enable) [
      "expected hardened openssh to enable fail2ban by default"
    ]
    ++ optionals (vpsConfig.boot.binfmt.emulatedSystems == []) [
      "expected emulation module to populate boot.binfmt.emulatedSystems"
    ]
    ++ optionals (vpsConfig.nix.registry != {}) [
      "expected headless profile to clear nix.registry"
    ];

  fleetInventory = importTOML (self + "/nix/systems/fleet.toml");
  managedHosts = attrNames (filterAttrs (_: nixos: nixos.config ? modules) self.nixosConfigurations);

  mkNixUnitTest = name: tests: let
    results = runTests tests;
    formatValue = value:
      if isAttrs value || isList value
      then toJSON value
      else toString value;
    renderFailure = res:
      pkgs.runCommandLocal "nix-test-${res.name}-diff" {
        nativeBuildInputs = [pkgs.deepdiff];
        expected = formatValue res.expected;
        actual = formatValue res.result;
        __structuredAttrs = true;
        strictDeps = true;
      } ''
        printf '%s\n' "$expected" > expected.txt
        printf '%s\n' "$actual" > actual.txt
        {
          printf 'FAIL %s\n' ${escapeShellArg res.name}
          deep diff expected.txt actual.txt || true
        } > "$out"
      '';
    failures = map renderFailure results;
  in
    pkgs.runCommandLocal "check-${name}" {
      inherit failures;
      __structuredAttrs = true;
      strictDeps = true;
    } ''
      if [ "''${#failures[@]}" -gt 0 ]; then
        for file in "''${failures[@]}"; do
          cat "$file" >&2
        done
        exit 1
      fi
      touch "$out"
    '';

  armSystem = "aarch64-linux";
  nixUnitTests = {
    testArmHost = {
      expr = (externalConsumer armSystem).config.system.build.toplevel.system;
      expected = armSystem;
    };
    testFleetMatchesManagedHosts = {
      expr = attrNames fleetInventory;
      expected = managedHosts;
    };
    testQuicWebJailFormatsMultilineRegex = {
      expr = {
        inherit (vpsConfig.services.fail2ban.jails.app.filter.Definition) failregex;
        inherit (vpsConfig.services.fail2ban.jails.app.settings) journalmatch port protocol;
      };
      expected = {
        failregex = "^fail1 <HOST>$\n    ^fail2 <HOST>$";
        journalmatch = "_SYSTEMD_UNIT=app.service";
        port = "http,https";
        protocol = "tcp,udp";
      };
    };
    testInstallerIsoKeepsPerlOutOfSystem = {
      expr = {
        inherit (self.nixosConfigurations.installer.config.services.userborn) enable;
        overlay = self.nixosConfigurations.installer.config.system.etc.overlay.enable;
        switchable = self.nixosConfigurations.installer.config.system.switch.enable;
      };
      expected = {
        enable = true;
        overlay = true;
        switchable = false;
      };
    };
  };

  externalConsumer = system:
    inputs.nixpkgs.lib.nixosSystem {
      modules = [
        self.nixosModules.default
        {
          nixpkgs.hostPlatform = system;
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "/dev/vda1";
            fsType = "ext4";
          };
          system.stateVersion = inputs.nixpkgs.lib.trivial.release;
          modules = {
            device.wiredInterface = "eth0";
            system.mainUser = "ops";
            services = {
              realityProxy = {
                enable = true;
                endpoint = "edge.example.com";
                users.client = {};
              };
              trafficShaping = {
                enable = true;
                interface = "eth0";
                uploadKbit = 50000;
                burstBytes = 2500000;
              };
              wireshark.enable = true;
            };
          };
        }
      ];
    };

  externalConfig = (externalConsumer pkgs.stdenv.hostPlatform.system).config;
  externalProxy = externalConfig.modules.services.realityProxy;
  externalErrors =
    (map (a: a.message) (filter (a: !a.assertion) externalConfig.assertions))
    ++ externalConfig.warnings
    ++ optionals (!externalConfig.services.sing-box.enable) [
      "expected exported realityProxy module to enable sing-box"
    ]
    ++ optionals (externalProxy.website.title != externalProxy.endpoint) [
      "expected fallback page title to match the public endpoint"
    ]
    ++ optionals (!(self.nixosModules ? wireshark && externalConfig.programs.wireshark.enable)) [
      "expected both standalone and bundled Wireshark exports"
    ]
    ++ optionals (!(externalConfig.systemd.services ? traffic-shaping)) [
      "expected exported trafficShaping module to define traffic-shaping service"
    ];
in
  {
    formatting = mkCheck "formatting" [pkgs.alejandra] "alejandra --check ${self}";
    lua-formatting = mkCheck "lua-formatting" [pkgs.stylua] "stylua --check ${self}";
    toml-formatting = mkCheck "toml-formatting" [pkgs.taplo] "taplo fmt --check ${self}";
    rust-formatting = mkCheck "rust-formatting" [pkgs.rustfmt] "${getExe lintBin} rust-fmt ${self}/rust ${rust.edition}";
    rust-clippy = mkCheck "rust-clippy" [pkgs.clippy pkgs.gcc pkgs.rustc] "${getExe lintBin} rust-clippy ${self}/rust ${clippyManifest}";
    nix-unit-tests = mkNixUnitTest "nix-unit-tests" nixUnitTests;
    networking-vm = pkgs.testers.runNixOSTest (import ./networking-vm.nix {inherit (self) nixosModules;});
    dns-vm = pkgs.testers.runNixOSTest (import ./dns-vm.nix {inherit (self) nixosModules;});
    nixos-eval-stats = mkJsonRustTest "nixos-eval-stats" "repo/eval-stats.rs";
    nixos-json = mkRustTest "nixos-json" "lib/json.rs";
    nixos-lint = mkJsonRustTest "nixos-lint" rust.lintSrc;
    nixos-task = mkRustTest "nixos-task" "repo/task.rs";
    stella-nvme = mkJsonRustTest "stella-nvme" "stella/nvme.rs";
    stella-rapl = mkRustTest "stella-rapl" "stella/rapl.rs";
    stella-perf = mkRustTest "stella-perf" "stella/perf.rs";
    stella-turbostat = mkRustTest "stella-turbostat" "stella/turbostat.rs";
    pihole-gravity = mkRustTest "pihole-gravity" "networking/pihole/gravity.rs";
    pihole-lists = mkJsonRustTest "pihole-lists" "networking/pihole/lists.rs";
    reality-harness = mkJsonRustTest "reality-harness" "networking/reality-proxy/harness.rs";
    reality-keys = mkRustTest "reality-keys" "networking/reality-proxy/keys.rs";
    reality-link = mkJsonRustTest "reality-link" "networking/reality-proxy/reality-link.rs";
    signed-upgrade-unit = mkRustTest "signed-upgrade-unit" "signed-upgrade/upgrade.rs";
    unbound-cache = mkRustTest "unbound-cache" "networking/pihole/cache.rs";
    traffic-shaping = mkRustTest "traffic-shaping" "networking/traffic-shaping.rs";
    zapret-cleanup = mkRustTest "zapret-cleanup" "networking/zapret/cleanup.rs";
    zapret-network-select = mkRustTest "zapret-network-select" "networking/zapret/network-select.rs";
    zapret-network-dispatcher = mkRustTest "zapret-network-dispatcher" "networking/zapret/network-dispatcher.rs";
    lint = mkCheck "lint" [pkgs.statix] "statix check -c ${self}/nix/flake/statix.toml ${self}";
    dead-code = mkCheck "dead-code" [pkgs.deadnix] "deadnix --fail ${self}";
    repo-policy = mkCheck "repo-policy" [] "${getExe lintBin} sources ${self}";
    spelling = mkCheck "spelling" [pkgs.typos] "typos --config ${self}/nix/flake/typos.toml ${self}";
    secrets = mkCheck "secrets" [pkgs.gitleaks] "gitleaks dir --no-banner --redact ${self}";
    warnings = mkCheck "warnings" [] ''
      warnings=${pkgs.writeText "eval-warnings" (concatLines allWarnings)}
      if [ -s "$warnings" ]; then
        cat "$warnings" >&2
        exit 1
      fi
    '';
    port-collisions = mkCheck "port-collisions" [] ''
      errors=${pkgs.writeText "port-collisions-errors" (concatLines portErrors)}
      if [ -s "$errors" ]; then
        cat "$errors" >&2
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
    exported-modules = mkCheck "exported-modules" [] ''
      errors=${pkgs.writeText "exported-modules-errors" (concatLines externalErrors)}
      if [ -s "$errors" ]; then
        cat "$errors" >&2
        exit 1
      fi
    '';
    t3code-usage = mkCheck "t3code-usage" [pkgs.nodejs_26] "node --test ${self}/nix/homes/seyhan/programs/t3code/usage.test.mjs";
  }
  // optionalAttrs pkgs.stdenv.hostPlatform.isx86_64 {
    aarch64-rust = rust.mkArmTests {
      inherit pkgs;
      jsonBins = jsonBinSources;
      plainBins = plainBinSources;
    };
  }
  // mergeAttrsList (mapAttrsToList hostChecks sameArchHosts)

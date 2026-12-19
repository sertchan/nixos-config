{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  inherit (builtins) filter;
  inherit (lib.attrsets) genAttrs;
  inherit (lib.meta) getExe';
  inherit (lib.modules) mkForce mkIf;
  inherit (lib.options) mkEnableOption;

  cfg = config.modules.services.zapret;
  zapret2 = config.services.zapret2;
  dev = config.modules.device;
  shared = import ./shared.nix {inherit config lib;};

  interfaces = filter (iface: iface != null) [dev.wirelessInterface dev.wiredInterface];
in {
  options.modules.services.zapret.enable = mkEnableOption "the zapret2 DPI bypass";

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = interfaces != [];
        message = "modules.services.zapret needs at least one network interface. Set modules.device.wirelessInterface or modules.device.wiredInterface";
      }
    ];

    environment.systemPackages = [zapret2.package];

    users = {
      users.zapret = {
        isSystemUser = true;
        inherit (shared) group;
        description = "zapret2 service user";
        shell = getExe' pkgs.shadow "nologin";
      };
      groups.zapret = {};
    };

    networking.nftables.enable = true;

    services.zapret2 = {
      enable = true;
      files = options.services.zapret2.files.default ++ [shared.strategy];
      firewall = {
        inherit interfaces;
        tcpPorts = [80 443];
        udpPorts = [];
      };
      extraOptions = [
        "--hostlist-auto-debug=${shared.debugLog}"
      ];
    };

    systemd = {
      services."nfqws2@default".serviceConfig =
        shared.nfqwsHardening
        // {
          User = shared.user;
          Group = shared.group;
          DynamicUser = mkForce false;
          StateDirectory = mkForce shared.stateDirectory;
          StateDirectoryMode = "0700";
        };

      tmpfiles.settings.zapret =
        genAttrs [shared.stateDir shared.networksDir shared.activityDir] (_: {
          d = {
            inherit (shared) user group;
            mode = "0700";
          };
        })
        // {
          ${shared.currentDir}.L = {
            inherit (shared) user group;
            argument = "networks/${shared.offlineNetwork}";
          };
        };
    };
  };
}
